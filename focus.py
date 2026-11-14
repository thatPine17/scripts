#!/usr/bin/env python3
"""focus - focus mode: block distracting sites and kill distracting apps.

  focus start 90m    begin a session (90m, 2h, 1h30m, or bare minutes)
  focus stop         end the session immediately
  focus status       show whether a session is running
  focus install      install + enable the root systemd service (run once)
  focus daemon       the enforcement loop (run by systemd, not by hand)

The daemon owns all state (/var/lib/focus/state.json), so closing the terminal
that ran `focus start` does not end the session. start/stop need root and
re-run themselves through sudo.
"""
import json
import os
import pwd
import re
import shutil
import signal
import subprocess
import sys
import time

# ---------------------------------------------------------------- config ----

SITES = [
    # Discord
    "discord.com", "discordapp.com", "discord.gg", "discordapp.net",
    "gateway.discord.gg", "cdn.discordapp.com", "media.discordapp.net",
    # TETR.IO
    "tetr.io", "ch.tetr.io",
    # Steam web
    "steampowered.com", "store.steampowered.com", "steamcommunity.com",
]

# Exact process names (comm / exe basename / argv0 basename, lowercased).
APP_NAMES = {"steam", "steam.sh", "steamwebhelper", "r2modman"}
# Substrings matched against exe / argv0 basename (Electron apps, Flatpaks).
APP_SUBSTRINGS = ("webcord", "r2modman", "tetrio", "tetr.io")
# Any process launched by Steam carries one of these; also catches Proton/wine.
STEAM_ENV = (b"SteamAppId=", b"SteamGameId=")
STEAM_PATH = "/steamapps/"

STATE_DIR = "/var/lib/focus"
STATE_FILE = f"{STATE_DIR}/state.json"
HOSTS = "/etc/hosts"
BEGIN = "# BEGIN focus"
END = "# END focus"
UNIT_SRC = os.path.join(os.path.dirname(os.path.realpath(__file__)), "focus.service")
UNIT_DST = "/etc/systemd/system/focus.service"

TICK = 1.0          # daemon loop interval, seconds
KILL_GRACE = 3.0    # SIGTERM -> SIGKILL delay, seconds
NOTIFY_EVERY = 5.0  # min seconds between kill notifications
MAX_SECONDS = 12 * 3600


# ----------------------------------------------------------------- state ----

def read_state():
    try:
        with open(STATE_FILE) as f:
            return json.load(f)
    except (FileNotFoundError, ValueError):
        return None


def write_state(state):
    os.makedirs(STATE_DIR, mode=0o755, exist_ok=True)
    tmp = STATE_FILE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f)
    os.chmod(tmp, 0o644)
    os.replace(tmp, STATE_FILE)


def clear_state():
    try:
        os.remove(STATE_FILE)
    except FileNotFoundError:
        pass


def active(state):
    return bool(state) and state.get("end", 0) > time.time()


def fmt_remaining(seconds):
    seconds = int(max(seconds, 0))
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    if h:
        return f"{h}h {m:02d}m"
    if m:
        return f"{m}m {s:02d}s"
    return f"{s}s"


# ----------------------------------------------------------------- hosts ----

def block_text():
    lines = [BEGIN]
    hosts = []
    for s in SITES:
        hosts.append(s)
        if s.count(".") == 1:  # apex domain -> add www
            hosts.append("www." + s)
    for h in hosts:
        lines.append(f"0.0.0.0 {h}")
        lines.append(f":: {h}")
    lines.append(END)
    return "\n".join(lines) + "\n"


def strip_block(text):
    out, skipping = [], False
    for line in text.splitlines():
        if line.strip() == BEGIN:
            skipping = True
            continue
        if line.strip() == END:
            skipping = False
            continue
        if not skipping:
            out.append(line)
    return ("\n".join(out).rstrip("\n") + "\n") if out else ""


def write_hosts(text):
    path = os.path.realpath(HOSTS)
    tmp = path + ".focus.tmp"
    with open(tmp, "w") as f:
        f.write(text)
    shutil.copymode(path, tmp)
    os.replace(tmp, path)
    if shutil.which("restorecon"):  # keep SELinux label (net_conf_t) correct
        subprocess.run(["restorecon", path], check=False,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def ensure_block(on):
    with open(HOSTS) as f:
        current = f.read()
    base = strip_block(current)
    wanted = base + "\n" + block_text() if on else base
    if wanted != current:
        write_hosts(wanted)


# ------------------------------------------------------------- processes ----

def read_proc(pid, name):
    try:
        with open(f"/proc/{pid}/{name}", "rb") as f:
            return f.read()
    except OSError:
        return b""


def matches(pid):
    """Return a short label if this process is blocked, else None."""
    comm = read_proc(pid, "comm").decode(errors="replace").strip().lower()
    argv = read_proc(pid, "cmdline").split(b"\0")
    argv0 = os.path.basename(argv[0].decode(errors="replace")).lower() if argv and argv[0] else ""
    try:
        exe = os.readlink(f"/proc/{pid}/exe")
    except OSError:
        exe = ""
    exe_base = os.path.basename(exe).lower()
    exe_base = exe_base.replace(" (deleted)", "")

    names = {comm, argv0, exe_base}
    # Script interpreters: `bash /path/steam.sh`
    if argv0 in ("bash", "sh", "python3", "python") and len(argv) > 1:
        names.add(os.path.basename(argv[1].decode(errors="replace")).lower())
    if names & APP_NAMES:
        return comm or argv0
    for n in (exe_base, argv0):
        if n and any(s in n for s in APP_SUBSTRINGS):
            return n
    if STEAM_PATH in exe:
        return exe_base
    env = read_proc(pid, "environ")
    if env and any(v.startswith(STEAM_ENV) for v in env.split(b"\0")):
        return comm or "steam game"
    return None


def scan():
    me = os.getpid()
    found = {}
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        pid = int(entry)
        if pid == me or pid == 1:
            continue
        label = matches(pid)
        if label:
            found[pid] = label
    return found


# ---------------------------------------------------------------- notify ----

def notify(uid, title, body=""):
    if not uid:
        return
    try:
        user = pwd.getpwuid(uid).pw_name
        subprocess.run(
            ["runuser", "-u", user, "--", "env",
             f"DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus",
             "notify-send", "-a", "focus", "-i", "dialog-information", title, body],
            check=False, timeout=5,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass


# ---------------------------------------------------------------- daemon ----

def run_daemon():
    termed = {}  # pid -> time SIGTERM was sent
    last_notify = 0.0
    was_active = False
    stop = []
    signal.signal(signal.SIGTERM, lambda *_: stop.append(1))
    signal.signal(signal.SIGINT, lambda *_: stop.append(1))

    while not stop:
        state = read_state()
        now = time.time()
        if active(state):
            was_active = True
            try:
                ensure_block(True)
            except OSError as e:
                print(f"hosts error: {e}", file=sys.stderr, flush=True)
            killed = []
            found = scan()
            for pid, label in found.items():
                sent = termed.get(pid)
                try:
                    if sent is None:
                        os.kill(pid, signal.SIGTERM)
                        termed[pid] = now
                        killed.append(label)
                    elif now - sent >= KILL_GRACE:
                        os.kill(pid, signal.SIGKILL)
                        termed[pid] = now
                except ProcessLookupError:
                    pass
            for pid in list(termed):
                if pid not in found:
                    del termed[pid]
            if killed and now - last_notify >= NOTIFY_EVERY:
                last_notify = now
                notify(state.get("uid"), "Focus mode",
                       "Closed: " + ", ".join(sorted(set(killed))))
        else:
            # No session (or it expired): make sure everything is reverted.
            try:
                ensure_block(False)
            except OSError as e:
                print(f"hosts error: {e}", file=sys.stderr, flush=True)
            if state is not None:
                clear_state()
            if was_active:
                was_active = False
                termed.clear()
                notify((state or {}).get("uid"), "Focus mode ended",
                       "Sites and apps are unblocked.")
        time.sleep(TICK)
    # SIGTERM from systemd: leave the block in place; the next daemon start
    # reverts it if the session has expired.


# ------------------------------------------------------------------- cli ----

def parse_duration(text):
    text = text.strip().lower()
    if text.isdigit():
        return int(text) * 60
    m = re.fullmatch(r"(?:(\d+)h)?(?:(\d+)m)?", text)
    if not m or not any(m.groups()):
        raise ValueError(f"bad duration: {text!r} (try 90m, 2h, 1h30m)")
    return int(m.group(1) or 0) * 3600 + int(m.group(2) or 0) * 60


def need_root():
    if os.geteuid() != 0:
        os.execvp("sudo", ["sudo", sys.executable, os.path.realpath(__file__)] + sys.argv[1:])


def daemon_running():
    r = subprocess.run(["systemctl", "is-active", "--quiet", "focus.service"])
    return r.returncode == 0


def cmd_start(args):
    if not args:
        sys.exit("usage: focus start <duration>   e.g. 90m, 2h, 1h30m")
    try:
        seconds = parse_duration(args[0])
    except ValueError as e:
        sys.exit(str(e))
    if not 0 < seconds <= MAX_SECONDS:
        sys.exit("duration must be between 1 minute and 12 hours")
    need_root()
    state = read_state()
    if active(state):
        sys.exit(f"already running ({fmt_remaining(state['end'] - time.time())} left). "
                 "Run `focus stop` first.")
    if not daemon_running():
        sys.exit("focus.service is not running. Run `focus install` first.")
    uid = int(os.environ.get("SUDO_UID", 0))
    running = sorted(set(scan().values()))
    write_state({"start": time.time(), "end": time.time() + seconds, "uid": uid})
    print(f"Focus started for {fmt_remaining(seconds)}.")
    if running:
        print("Will be closed within ~1s: " + ", ".join(running))
    notify(uid, "Focus mode on", f"{fmt_remaining(seconds)}. Distractions blocked.")


def cmd_stop():
    need_root()
    state = read_state()
    if not active(state):
        clear_state()
        ensure_block(False)
        print("No focus session running.")
        return
    clear_state()
    ensure_block(False)
    print("Focus ended.")
    notify(state.get("uid"), "Focus mode ended", "Sites and apps are unblocked.")


def cmd_status():
    state = read_state()
    if active(state):
        print(f"Focus ON, {fmt_remaining(state['end'] - time.time())} left.")
    else:
        print("Focus off.")
    if not daemon_running():
        print("Warning: focus.service is not running (`focus install`).")


def cmd_install():
    need_root()
    if not os.path.exists(UNIT_SRC):
        sys.exit(f"missing {UNIT_SRC}")
    shutil.copy(UNIT_SRC, UNIT_DST)
    for cmd in (["systemctl", "daemon-reload"],
                ["systemctl", "enable", "--now", "focus.service"]):
        subprocess.run(cmd, check=True)
    print("Installed and started focus.service.")


def main():
    argv = sys.argv[1:]
    if not argv or argv[0] in ("-h", "--help", "help"):
        print(__doc__)
        return
    cmd, rest = argv[0], argv[1:]
    if cmd == "daemon":
        run_daemon()
    elif cmd == "start":
        cmd_start(rest)
    elif cmd == "stop":
        cmd_stop()
    elif cmd == "status":
        cmd_status()
    elif cmd == "install":
        cmd_install()
    else:
        sys.exit(f"unknown command: {cmd}\n\n{__doc__}")


if __name__ == "__main__":
    main()
