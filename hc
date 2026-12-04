#!/usr/bin/env python3
"""hc: manage healthchecks.io checks from the terminal (Management API v3).

Key: HC_API_KEY (read-write) in ~/.config/hc/env. Ping URLs are secrets and are
only printed by `hc url`.
"""
import argparse
import json
import os
import re
import sys
import tomllib
import urllib.error
import urllib.request
from pathlib import Path

CONFIG = Path(os.environ.get("HC_CONFIG_DIR", "~/.config/hc")).expanduser()
UNITS = {"s": 1, "m": 60, "h": 3600, "d": 86400}


def die(msg):
    sys.exit(f"hc: {msg}")


def setting(name, default=""):
    if os.environ.get(name):
        return os.environ[name]
    env = CONFIG / "env"
    if env.exists():
        for line in env.read_text().splitlines():
            key, sep, value = line.partition("=")
            if sep and key.strip() == name:
                return value.strip().strip("\"'")
    return default


def api(path, body=None, method=None):
    key = setting("HC_API_KEY")
    if not key:
        die(f"HC_API_KEY is empty in {CONFIG / 'env'}")
    url = setting("HC_BASE", "https://healthchecks.io").rstrip("/") + "/api/v3/" + path
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        url, data=data, method=method or ("GET" if body is None else "POST"),
        headers={"X-Api-Key": key, "Content-Type": "application/json", "User-Agent": "hc-cli"})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        hint = {401: "bad API key", 403: "not allowed (read-only key, or 20-check limit)"}
        die(f"HTTP {e.code} {hint.get(e.code, e.reason)}")
    except (urllib.error.URLError, TimeoutError) as e:
        die(f"cannot reach healthchecks: {e}")


def seconds(value):
    m = re.fullmatch(r"(\d+)([smhd]?)", str(value))
    if not m:
        die(f"bad duration {value!r} (use 90s, 5m, 1h, 7d)")
    return int(m[1]) * UNITS[m[2] or "s"]


def human(n):
    for unit in "dhm":
        if n and n % UNITS[unit] == 0:
            return f"{n // UNITS[unit]}{unit}"
    return f"{n}s"


def checks():
    return api("checks/")["checks"]


def find(name):
    hits = [c for c in checks() if name in (c["name"], c.get("slug"))]
    if len(hits) != 1:
        die(f"{len(hits)} checks match {name!r}")
    if "uuid" not in hits[0]:
        die("this key is read-only; a read-write key is needed")
    return hits[0]


def cmd_list(a):
    rows = sorted(checks(), key=lambda c: c["name"])
    print(f"{'NAME':28} {'STATUS':8} {'PERIOD':16} {'GRACE':6} LAST PING")
    for c in rows:
        period = c.get("schedule") or human(c.get("timeout", 0))
        print(f"{c['name']:28} {c['status']:8} {period:16} {human(c['grace']):6} "
              f"{(c.get('last_ping') or '-')[:19]}")


def cmd_add(a):
    if any(c["name"] == a.name for c in checks()):
        die(f"{a.name!r} already exists")
    api("checks/", {"name": a.name, "slug": a.name, "timeout": seconds(a.every),
                    "grace": seconds(a.grace), "channels": a.channels})
    print(f"created {a.name}")


def cmd_pause(a):
    api(f"checks/{find(a.name)['uuid']}/pause", {})
    print(f"paused {a.name}")


def cmd_resume(a):
    api(f"checks/{find(a.name)['uuid']}/resume", {})
    print(f"resumed {a.name}")


def cmd_rm(a):
    uuid = find(a.name)["uuid"]
    if not a.yes and input(f"delete {a.name} and its history? [y/N] ").lower() != "y":
        die("cancelled")
    api(f"checks/{uuid}", method="DELETE")
    print(f"deleted {a.name}")


def cmd_log(a):
    for p in api(f"checks/{find(a.name)['uuid']}/pings/")["pings"][:a.limit]:
        print(f"{p['date'][:19]}  {p['type']}")


def cmd_url(a):
    print(find(a.name)["ping_url"])


def cmd_channels(a):
    for c in api("channels/")["channels"]:
        print(f"{c['kind']:10} {c['name'] or '(unnamed)':30} {c['id']}")


def wanted(entry, channel_ids):
    """One [[check]] table -> API fields."""
    unknown = set(entry) - {"name", "slug", "every", "schedule", "tz", "grace",
                            "desc", "tags", "channels"}
    if unknown or "name" not in entry:
        die(f"bad check entry {entry.get('name', '?')!r}: unknown {sorted(unknown)} or no name")
    out = {k: entry[k] for k in ("name", "slug", "schedule", "tz", "desc", "tags") if k in entry}
    if "every" in entry:
        out["timeout"] = seconds(entry["every"])
    if "grace" in entry:
        out["grace"] = seconds(entry["grace"])
    if "channels" in entry:
        ids = []
        for name in entry["channels"]:
            if name not in channel_ids:
                die(f"no integration named {name!r} (see `hc channels`)")
            ids.append(channel_ids[name])
        out["channels"] = ",".join(sorted(ids))
    return out


def cmd_apply(a):
    """Create or update the checks in checks.toml. Never deletes."""
    path = Path(a.file) if a.file else CONFIG / "checks.toml"
    if not path.exists():
        die(f"{path} does not exist")
    entries = tomllib.loads(path.read_text()).get("check", [])
    channel_ids = {c["name"]: c["id"] for c in api("channels/")["channels"] if c["name"]}
    plan = [wanted(e, channel_ids) for e in entries]  # validate all before changing any
    current = checks()
    for want in plan:
        hits = [c for c in current if c["name"] == want["name"]]
        if len(hits) > 1:
            die(f"several checks are named {want['name']!r}")
        if not hits:
            print(f"create {want['name']}")
            if not a.dry_run:
                api("checks/", {"channels": "*", **want})
            continue
        have = dict(hits[0])
        have["channels"] = ",".join(sorted(filter(None, have.get("channels", "").split(","))))
        changed = {k: v for k, v in want.items() if have.get(k) != v}
        if not changed:
            continue
        print(f"update {want['name']}: {', '.join(changed)}")
        if not a.dry_run:
            if "uuid" not in have:
                die("this key is read-only; a read-write key is needed")
            api(f"checks/{have['uuid']}", changed)


def cmd_export(a):
    """Print the existing checks as checks.toml."""
    names = {c["id"]: c["name"] for c in api("channels/")["channels"]}
    for c in sorted(checks(), key=lambda c: c["name"]):
        print("[[check]]")
        for key in ("name", "slug", "desc", "tags", "schedule", "tz"):
            if c.get(key):
                print(f"{key} = {json.dumps(c[key], ensure_ascii=False)}")
        if not c.get("schedule"):
            print(f'every = "{human(c["timeout"])}"')
        print(f'grace = "{human(c["grace"])}"')
        ids = [i for i in c.get("channels", "").split(",") if i]
        if ids and all(names.get(i) for i in ids):
            print(f"channels = {json.dumps([names[i] for i in ids], ensure_ascii=False)}")
        print()


def main():
    p = argparse.ArgumentParser(prog="hc", description=__doc__.splitlines()[0])
    sub = p.add_subparsers(dest="cmd", required=True)

    def cmd(name, fn, help_, takes_name=False):
        s = sub.add_parser(name, help=help_)
        s.set_defaults(fn=fn)
        if takes_name:
            s.add_argument("name")
        return s

    cmd("list", cmd_list, "all checks and their status")
    s = cmd("add", cmd_add, "create a check", True)
    s.add_argument("--every", required=True, help="expected ping period, e.g. 5m")
    s.add_argument("--grace", default="1h")
    s.add_argument("--channels", default="*", help="integration names, comma separated (default all)")
    cmd("pause", cmd_pause, "stop alerting (the next ping resumes it)", True)
    cmd("resume", cmd_resume, "resume a paused check", True)
    cmd("rm", cmd_rm, "delete a check", True).add_argument("--yes", action="store_true")
    cmd("log", cmd_log, "recent pings", True).add_argument("--limit", type=int, default=20)
    cmd("url", cmd_url, "print the ping URL (secret)", True)
    cmd("channels", cmd_channels, "notification integrations")
    s = cmd("apply", cmd_apply, "create/update checks from checks.toml")
    s.add_argument("--dry-run", action="store_true")
    s.add_argument("--file")
    cmd("export", cmd_export, "print current checks as TOML")
    a = p.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
