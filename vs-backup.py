#!/usr/bin/env python3
"""
Vintage Story Auto-Backup Daemon

Monitors for Vintage Story process and creates compressed backups:
- Immediate backup when game starts
- Periodic backups while game is running (default: every 30 minutes)
- Smart retention policy:
  - Keep all backups for 3 days
  - Keep first and last backup of each day for 7 days
  - Delete everything older than 7 days
"""

import configparser
import logging
import os
import shutil
import subprocess
import sys
import time
from datetime import datetime, timedelta
from pathlib import Path
from typing import Optional

import psutil

# --- Configuration ---

DEFAULT_CONFIG = {
    "source": "/home/Yehia/.var/app/at.vintagestory.VintageStory/config/VintagestoryData",
    "destination": "/home/Yehia/Documents/VintageStory_Backups",
    "backup_interval_minutes": "30",
    "poll_interval_seconds": "5",
    "compression_level": "3",  # zstd level 1-19, 3 is fast and decent
    "exclude_dirs": "Cache,Logs,BackupSaves,Maps",  # Comma-separated, empty to include all
    "retention_all_days": "3",  # Keep all backups for this many days
    "retention_daily_days": "7",  # Keep first+last backup per day for this many days
}

CONFIG_PATH = Path.home() / ".config" / "vs-backup" / "config.ini"
LOG_FORMAT = "%(asctime)s [%(levelname)s] %(message)s"


def load_config() -> dict:
    """Load configuration from file, creating default if missing."""
    config = configparser.ConfigParser()

    if CONFIG_PATH.exists():
        config.read(CONFIG_PATH)

    # Merge with defaults
    result = DEFAULT_CONFIG.copy()
    if "vs-backup" in config:
        result.update(config["vs-backup"])

    return result


def save_default_config():
    """Save default configuration file if it doesn't exist."""
    if CONFIG_PATH.exists():
        return

    CONFIG_PATH.parent.mkdir(parents=True, exist_ok=True)

    config = configparser.ConfigParser()
    config["vs-backup"] = DEFAULT_CONFIG

    with open(CONFIG_PATH, "w") as f:
        config.write(f)

    logging.info(f"Created default config at {CONFIG_PATH}")


def is_vintagestory_running() -> bool:
    """Check if Vintage Story game is running (not just browser tabs with VS URLs)."""
    for proc in psutil.process_iter(["name", "cmdline", "exe"]):
        try:
            name = (proc.info["name"] or "").lower()
            exe = (proc.info["exe"] or "").lower()
            cmdline = proc.info["cmdline"] or []

            # Check for actual game executable (not browser URLs)
            # VS Launcher: /home/user/.config/VSLGameVersions/X.X.X/Vintagestory
            # Flatpak: process name is Vintagestory with flatpak in cmdline

            # Method 1: Process name is exactly "Vintagestory" (case insensitive)
            if name == "vintagestory":
                return True

            # Method 2: Executable path contains VSLGameVersions (VS Launcher)
            if "vslgameversions" in exe and "vintagestory" in exe:
                return True

            # Method 3: Flatpak - look for the app ID being run
            if cmdline:
                cmdline_str = " ".join(cmdline).lower()
                # Flatpak run command
                if (
                    "flatpak" in cmdline_str
                    and "at.vintagestory.vintagestory" in cmdline_str
                ):
                    return True

        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue

    return False


def create_backup(config: dict, backup_type: str = "") -> Optional[Path]:
    """Create a compressed backup of the Vintage Story data folder.

    Args:
        config: Configuration dictionary
        backup_type: Optional type suffix like "initial" or "final"
    """
    source = Path(config["source"])
    dest_dir = Path(config["destination"])
    compression_level = int(config["compression_level"])
    exclude_dirs = [d.strip() for d in config["exclude_dirs"].split(",") if d.strip()]

    if not source.exists():
        logging.error(f"Source directory does not exist: {source}")
        return None

    dest_dir.mkdir(parents=True, exist_ok=True)

    timestamp = datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
    if backup_type:
        backup_name = f"vs-backup_{timestamp}_{backup_type}.tar.zst"
    else:
        backup_name = f"vs-backup_{timestamp}.tar.zst"
    backup_path = dest_dir / backup_name

    logging.info(f"Creating backup: {backup_name}")

    # Build tar command with exclusions
    exclude_args = []
    for d in exclude_dirs:
        exclude_args.extend(["--exclude", d])

    # Use nice and ionice to lower priority
    # Pipe tar through zstd for compression (more compatible than tar --zstd --options)
    try:
        # tar creates archive, pipes to zstd for compression
        tar_cmd = [
            "nice",
            "-n",
            "19",
            "ionice",
            "-c",
            "3",
            "tar",
            "-cf",
            "-",  # Output to stdout
            "-C",
            str(source.parent),
            *exclude_args,
            source.name,
        ]

        zstd_cmd = [
            "nice",
            "-n",
            "19",
            "ionice",
            "-c",
            "3",
            "zstd",
            f"-{compression_level}",  # Compression level
            "-o",
            str(backup_path),
        ]

        # Run tar | zstd pipeline
        tar_proc = subprocess.Popen(
            tar_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE
        )

        zstd_proc = subprocess.Popen(
            zstd_cmd,
            stdin=tar_proc.stdout,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )

        # Allow tar to receive SIGPIPE if zstd exits
        tar_proc.stdout.close()

        # Wait for completion
        zstd_stdout, zstd_stderr = zstd_proc.communicate()
        tar_proc.wait()

        if tar_proc.returncode != 0 or zstd_proc.returncode != 0:
            tar_stderr = tar_proc.stderr.read().decode() if tar_proc.stderr else ""
            logging.error(
                f"Backup failed: tar={tar_proc.returncode}, zstd={zstd_proc.returncode}"
            )
            logging.error(f"tar stderr: {tar_stderr}")
            logging.error(f"zstd stderr: {zstd_stderr.decode()}")
            return None

        size_mb = backup_path.stat().st_size / (1024 * 1024)
        logging.info(f"Backup complete: {backup_name} ({size_mb:.1f} MB)")
        return backup_path

    except Exception as e:
        logging.error(f"Backup failed with exception: {e}")
        return None


def parse_backup_timestamp(filename: str) -> Optional[datetime]:
    """Extract timestamp from backup filename."""
    # Format: vs-backup_2026-04-06_14-30-00.tar.zst
    # Or: vs-backup_2026-04-06_14-30-00_initial.tar.zst
    # Or: vs-backup_2026-04-06_14-30-00_final.tar.zst
    try:
        parts = filename.replace("vs-backup_", "").replace(".tar.zst", "")
        # Remove _initial or _final suffix if present
        for suffix in ["_initial", "_final"]:
            if parts.endswith(suffix):
                parts = parts[: -len(suffix)]
                break
        return datetime.strptime(parts, "%Y-%m-%d_%H-%M-%S")
    except ValueError:
        return None


def cleanup_old_backups(config: dict):
    """
    Apply retention policy:
    - Keep all backups for retention_all_days
    - Keep first and last backup of each day for retention_daily_days
    - Delete everything older
    """
    dest_dir = Path(config["destination"])
    retention_all = int(config["retention_all_days"])
    retention_daily = int(config["retention_daily_days"])

    if not dest_dir.exists():
        return

    now = datetime.now()
    cutoff_all = now - timedelta(days=retention_all)
    cutoff_daily = now - timedelta(days=retention_daily)

    # Group backups by date
    backups_by_date: dict[str, list[tuple[Path, datetime]]] = {}

    for backup_file in dest_dir.glob("vs-backup_*.tar.zst"):
        ts = parse_backup_timestamp(backup_file.name)
        if ts is None:
            continue

        date_key = ts.strftime("%Y-%m-%d")
        if date_key not in backups_by_date:
            backups_by_date[date_key] = []
        backups_by_date[date_key].append((backup_file, ts))

    # Sort each day's backups by time
    for date_key in backups_by_date:
        backups_by_date[date_key].sort(key=lambda x: x[1])

    # Determine which to keep and which to delete
    to_delete = []

    for date_key, backups in backups_by_date.items():
        if not backups:
            continue

        first_backup = backups[0]
        last_backup = backups[-1]

        for backup_file, ts in backups:
            # Older than retention_daily? Delete everything
            if ts < cutoff_daily:
                to_delete.append(backup_file)
            # Between cutoff_all and cutoff_daily? Keep only first and last
            elif ts < cutoff_all:
                if backup_file != first_backup[0] and backup_file != last_backup[0]:
                    to_delete.append(backup_file)
            # Within retention_all? Keep all
            # (no action needed)

    # Delete old backups
    for backup_file in to_delete:
        try:
            backup_file.unlink()
            logging.info(f"Deleted old backup: {backup_file.name}")
        except Exception as e:
            logging.error(f"Failed to delete {backup_file.name}: {e}")


def send_notification(title: str, message: str):
    """Send a desktop notification (optional, fails silently)."""
    try:
        subprocess.run(
            ["notify-send", "-a", "VS Backup", title, message],
            capture_output=True,
            timeout=5,
        )
    except Exception:
        pass  # Notifications are optional


def main():
    """Main daemon loop."""
    # Setup logging
    logging.basicConfig(
        level=logging.INFO,
        format=LOG_FORMAT,
        handlers=[logging.StreamHandler(sys.stdout)],
    )

    logging.info("Vintage Story Backup Daemon starting...")

    # Load/create config
    save_default_config()
    config = load_config()

    poll_interval = int(config["poll_interval_seconds"])
    backup_interval = int(config["backup_interval_minutes"]) * 60  # Convert to seconds

    logging.info(f"Source: {config['source']}")
    logging.info(f"Destination: {config['destination']}")
    logging.info(f"Backup interval: {config['backup_interval_minutes']} minutes")
    logging.info(f"Excluding: {config['exclude_dirs']}")

    game_was_running = False
    last_backup_time: Optional[float] = None

    while True:
        try:
            game_running = is_vintagestory_running()

            # Game just started
            if game_running and not game_was_running:
                logging.info("Vintage Story started - creating initial backup")
                send_notification("VS Backup", "Game started - creating backup...")

                if create_backup(config, backup_type="initial"):
                    send_notification("VS Backup", "Initial backup complete")
                    last_backup_time = time.time()

                cleanup_old_backups(config)

            # Game is running - check if it's time for periodic backup
            elif game_running and last_backup_time is not None:
                elapsed = time.time() - last_backup_time
                if elapsed >= backup_interval:
                    logging.info("Creating periodic backup")

                    if create_backup(config):
                        last_backup_time = time.time()

                    cleanup_old_backups(config)

            # Game stopped - create final backup
            elif not game_running and game_was_running:
                logging.info("Vintage Story stopped - creating exit backup")
                send_notification("VS Backup", "Game closed - creating final backup...")

                if create_backup(config, backup_type="final"):
                    send_notification("VS Backup", "Exit backup complete")

                cleanup_old_backups(config)
                last_backup_time = None

            game_was_running = game_running

        except Exception as e:
            logging.error(f"Error in main loop: {e}")

        time.sleep(poll_interval)


if __name__ == "__main__":
    main()
