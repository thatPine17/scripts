#!/usr/bin/env python3
import evdev
from evdev import UInput, ecodes as e
import sys
import os
import select
import time
import subprocess
import pwd
import json

# --- CONFIGURATION (Now loaded from JSON) ---
CONFIG_FILE = "/home/Yehia/.config/dual-cursor/config.json"


def load_config():
    if not os.path.exists(CONFIG_FILE):
        print(f"[!] Config file missing at {CONFIG_FILE}. Please create it.")
        sys.exit(1)
    with open(CONFIG_FILE, "r") as f:
        return json.load(f)


cfg = load_config()

MAIN_MOUSE_ID = cfg.get("main_mouse_id")
SEC_MOUSE_ID = cfg.get("sec_mouse_id")
SENSITIVITY = cfg.get("sensitivity", 1.2)
USER_NAME = cfg.get("user_name", "root")
REFRESH_RATE = cfg.get("refresh_rate_hz", 60)
INACTIVITY_LIMIT = cfg.get("inactivity_timeout_seconds", 300)

STATE_FILE = "/tmp/dual_cursor_state.json"
LIVE_STATE_FILE = "/dev/shm/dual_cursor_live.json"

GRID_MAX = 10000.0
SPEED_X = (GRID_MAX / 3840.0) * SENSITIVITY
SPEED_Y = (GRID_MAX / 1080.0) * SENSITIVITY
FRAME_TIME = 1.0 / REFRESH_RATE
# ---------------------

PATH_MAIN = f"/dev/input/by-id/{MAIN_MOUSE_ID}"
PATH_SEC = f"/dev/input/by-id/{SEC_MOUSE_ID}"


def notify(title, message, icon="input-mouse"):
    try:
        uid = pwd.getpwnam(USER_NAME).pw_uid
        cmd = [
            "sudo",
            "-u",
            USER_NAME,
            "env",
            f"DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus",
            "WAYLAND_DISPLAY=wayland-0",
            "DISPLAY=:0",
            f"XDG_RUNTIME_DIR=/run/user/{uid}",
            "notify-send",
            title,
            message,
            "-i",
            icon,
            "-a",
            "Dual Cursor",
        ]
        subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass


def load_state():
    default_state = {"main_pos": [5000.0, 5000.0], "sec_pos": [5000.0, 5000.0]}
    try:
        if os.path.exists(STATE_FILE):
            with open(STATE_FILE, "r") as f:
                data = json.load(f)
                return data.get("main_pos", default_state["main_pos"]), data.get(
                    "sec_pos", default_state["sec_pos"]
                )
    except Exception:
        pass
    return default_state["main_pos"], default_state["sec_pos"]


def save_state(main_pos, sec_pos):
    try:
        with open(STATE_FILE, "w") as f:
            json.dump({"main_pos": main_pos, "sec_pos": sec_pos}, f)
    except Exception:
        pass


print(f"[*] Starting Dual-Memory Cursor Daemon (Target: {REFRESH_RATE}Hz)...")

fd_to_device = {}
mouse_main = None
mouse_sec = None

try:
    if os.path.exists(PATH_MAIN):
        mouse_main = evdev.InputDevice(PATH_MAIN)
        mouse_main.grab()
        fd_to_device[mouse_main.fd] = mouse_main
    if os.path.exists(PATH_SEC):
        mouse_sec = evdev.InputDevice(PATH_SEC)
        mouse_sec.grab()
        fd_to_device[mouse_sec.fd] = mouse_sec

    if not fd_to_device:
        sys.exit(1)
except Exception:
    sys.exit(1)

capabilities = {
    e.EV_KEY: [
        e.BTN_LEFT,
        e.BTN_RIGHT,
        e.BTN_MIDDLE,
        e.BTN_SIDE,
        e.BTN_EXTRA,
        e.KEY_LEFTCTRL,
        e.KEY_V,
        e.KEY_BACKSPACE,
    ],
    e.EV_ABS: [
        (
            e.ABS_X,
            evdev.AbsInfo(
                value=0, min=0, max=int(GRID_MAX), fuzz=0, flat=0, resolution=0
            ),
        ),
        (
            e.ABS_Y,
            evdev.AbsInfo(
                value=0, min=0, max=int(GRID_MAX), fuzz=0, flat=0, resolution=0
            ),
        ),
    ],
    e.EV_REL: [e.REL_X, e.REL_Y, e.REL_WHEEL, e.REL_HWHEEL],
}

try:
    ui = UInput(
        capabilities,
        name="Virtual Absolute Mouse & Macro Board",
        version=0x0100,
        bustype=e.BUS_VIRTUAL,
        input_props=[e.INPUT_PROP_POINTER],
    )
except Exception:
    sys.exit(1)

main_pos, sec_pos = load_state()
active_mouse = None
last_save_time = time.time()
last_live_time = time.time()
last_health_check = time.time()

last_activity_main = time.time()
last_activity_sec = time.time()
main_present = mouse_main is not None
sec_present = mouse_sec is not None

# GAMING MODE STATE
gaming_mode = False
side_held = False
extra_held = False

# Ensure the live state file exists with baseline data before we start the fast loop
with open(LIVE_STATE_FILE + ".tmp", "w") as f:
    json.dump(
        {
            "active": "main",
            "main_pos": main_pos,
            "sec_pos": sec_pos,
            "last_activity_main": last_activity_main,
            "last_activity_sec": last_activity_sec,
            "main_present": main_present,
            "sec_present": sec_present,
            "inactivity_limit": INACTIVITY_LIMIT,
        },
        f,
    )
os.rename(LIVE_STATE_FILE + ".tmp", LIVE_STATE_FILE)

try:
    while True:
        r, w, x = select.select(fd_to_device.keys(), [], [], 1.0)
        now = time.time()

        if now - last_save_time > 5.0:
            save_state(main_pos, sec_pos)
            last_save_time = now

        if now - last_health_check > 10.0:
            last_health_check = now
            try:
                subprocess.check_output(["pgrep", "-f", "cursor_overlay.py"])
            except subprocess.CalledProcessError:
                notify(
                    "Dual Cursor Error",
                    "The visual overlay crashed or was closed! Restarting it...",
                    "dialog-error",
                )
                try:
                    uid = pwd.getpwnam(USER_NAME).pw_uid
                    cmd = [
                        "sudo",
                        "-u",
                        USER_NAME,
                        "env",
                        f"DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus",
                        "WAYLAND_DISPLAY=wayland-0",
                        "DISPLAY=:0",
                        f"XDG_RUNTIME_DIR=/run/user/{uid}",
                        "python3",
                        "/home/Yehia/scripts/cursor_overlay.py",
                    ]
                    subprocess.Popen(
                        cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
                    )
                except Exception:
                    pass

        # DYNAMIC REFRESH RATE (Atomic Writes)
        if now - last_live_time > FRAME_TIME:
            try:
                active_str = "main" if active_mouse in (mouse_main, None) else "sec"
                with open(LIVE_STATE_FILE + ".tmp", "w") as f:
                    json.dump(
                        {
                            "active": active_str,
                            "main_pos": main_pos,
                            "sec_pos": sec_pos,
                            "last_activity_main": last_activity_main,
                            "last_activity_sec": last_activity_sec,
                            "main_present": main_present,
                            "sec_present": sec_present,
                            "inactivity_limit": INACTIVITY_LIMIT,
                        },
                        f,
                    )
                os.rename(LIVE_STATE_FILE + ".tmp", LIVE_STATE_FILE)
                last_live_time = now
            except Exception:
                pass

        for fd in r:
            device = fd_to_device[fd]
            try:
                for event in device.read():
                    is_main = device == mouse_main
                    pos = main_pos if is_main else sec_pos

                    if is_main:
                        last_activity_main = now
                    else:
                        last_activity_sec = now

                    if active_mouse != device:
                        active_mouse = device
                        ui.write(e.EV_ABS, e.ABS_X, int(pos[0]))
                        ui.write(e.EV_ABS, e.ABS_Y, int(pos[1]))
                        ui.syn()

                    if event.type == e.EV_REL:
                        if event.code == e.REL_X:
                            pos[0] = max(
                                0.0, min(GRID_MAX, pos[0] + (event.value * SPEED_X))
                            )
                            # Only broadcast Absolute Desktop X if the main mouse isn't currently using Relative
                            if not (is_main and gaming_mode):
                                ui.write(e.EV_ABS, e.ABS_X, int(pos[0]))
                            else:
                                ui.write(e.EV_REL, e.REL_X, event.value)
                        elif event.code == e.REL_Y:
                            pos[1] = max(
                                0.0, min(GRID_MAX, pos[1] + (event.value * SPEED_Y))
                            )
                            # Only broadcast Absolute Desktop Y if the main mouse isn't currently using Relative
                            if not (is_main and gaming_mode):
                                ui.write(e.EV_ABS, e.ABS_Y, int(pos[1]))
                            else:
                                ui.write(e.EV_REL, e.REL_Y, event.value)
                        elif event.code in [e.REL_WHEEL, e.REL_HWHEEL]:
                            ui.write(e.EV_REL, event.code, event.value)
                        ui.syn()

                    if event.type == e.EV_REL:
                        if event.code == e.REL_X:
                            pos[0] = max(
                                0.0, min(GRID_MAX, pos[0] + (event.value * SPEED_X))
                            )
                            # If gaming mode is ON for UGreen, ONLY send Relative coords
                            if is_main and gaming_mode:
                                ui.write(e.EV_REL, e.REL_X, event.value)
                            else:
                                ui.write(e.EV_ABS, e.ABS_X, int(pos[0]))
                        elif event.code == e.REL_Y:
                            pos[1] = max(
                                0.0, min(GRID_MAX, pos[1] + (event.value * SPEED_Y))
                            )
                            # If gaming mode is ON for UGreen, ONLY send Relative coords
                            if is_main and gaming_mode:
                                ui.write(e.EV_REL, e.REL_Y, event.value)
                            else:
                                ui.write(e.EV_ABS, e.ABS_Y, int(pos[1]))
                        elif event.code in [e.REL_WHEEL, e.REL_HWHEEL]:
                            ui.write(e.EV_REL, event.code, event.value)
                        ui.syn()

                    elif event.type == e.EV_KEY:
                        # --- GAMING MODE TOGGLE LOGIC ---
                        if is_main and event.code in [e.BTN_SIDE, e.BTN_EXTRA]:
                            if event.code == e.BTN_SIDE:
                                side_held = event.value == 1
                            if event.code == e.BTN_EXTRA:
                                extra_held = event.value == 1

                            # If both are pressed simultaneously, toggle the mode!
                            if side_held and extra_held:
                                gaming_mode = not gaming_mode
                                state_msg = (
                                    "ON (Minecraft Mode)"
                                    if gaming_mode
                                    else "OFF (Dual Desktop Mode)"
                                )
                                notify(
                                    "Game Mode",
                                    f"UGREEN Gaming Mode is now {state_msg}",
                                    "input-mouse",
                                )
                                # Wait a tiny bit so the user can release the buttons without triggering macros
                                time.sleep(0.5)
                                side_held = False
                                extra_held = False
                                ui.syn()
                                continue
                        # --------------------------------

                        if event.code == e.BTN_EXTRA and is_main:
                            if event.value == 1:
                                ui.write(e.EV_KEY, e.KEY_LEFTCTRL, 1)
                                ui.write(e.EV_KEY, e.KEY_V, 1)
                            elif event.value == 0:
                                ui.write(e.EV_KEY, e.KEY_V, 0)
                                ui.write(e.EV_KEY, e.KEY_LEFTCTRL, 0)
                            ui.syn()
                        elif event.code == e.BTN_SIDE and is_main:
                            ui.write(e.EV_KEY, e.KEY_BACKSPACE, event.value)
                            ui.syn()
                        elif event.code in [e.BTN_LEFT, e.BTN_RIGHT, e.BTN_MIDDLE]:
                            ui.write(e.EV_KEY, event.code, event.value)
                            ui.syn()

            except OSError:
                save_state(main_pos, sec_pos)
                time.sleep(2)
                sys.exit(1)

except KeyboardInterrupt:
    pass
finally:
    save_state(main_pos, sec_pos)
    if mouse_main:
        mouse_main.ungrab()
    if mouse_sec:
        mouse_sec.ungrab()
    ui.close()
