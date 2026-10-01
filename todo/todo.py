#!/usr/bin/env python3
"""todo — a fast TUI to-do list app.

Data stored as plain text (sync-friendly).
Format:
  ## Category
  [ ] Task | due_date | description
  [x] Done task @done(YYYY-MM-DD)
"""

import calendar
import curses
import os
import re
import subprocess
import sys
from dataclasses import dataclass, field
from datetime import date, timedelta
from pathlib import Path
from typing import Optional

TASKS_FILE = Path(
    os.environ.get("TODO_FILE", "/home/Yehia/Desktop/syncthing/tasks.txt")
)


# ── Data Model ──────────────────────────────────────────────────────────────


@dataclass
class Task:
    description: str
    due_date: Optional[str] = None
    description_long: Optional[str] = None
    done: bool = False
    done_date: Optional[str] = None
    priority: int = 3

    def to_line(self) -> str:
        prefix = "[x]" if self.done else "[ ]"
        parts = [self.description]
        if self.due_date is not None or self.description_long is not None:
            parts.append(self.due_date or "")
            if self.description_long is not None:
                parts.append(self.description_long)
        line = f"{prefix} {' | '.join(parts)}"
        tags = []
        if self.done_date:
            tags.append(f"@done({self.done_date})")
        if self.priority != 3:
            tags.append(f"@p({self.priority})")
        if tags:
            line += " " + " ".join(tags)
        return line

    def display(self) -> str:
        parts = [self.description]
        if self.due_date:
            parts.append(self.due_date)
        if self.description_long:
            parts.append(self.description_long)
        s = " | ".join(parts)
        return s


@dataclass
class Category:
    name: str
    tasks: list = field(default_factory=list)


# ── File I/O ────────────────────────────────────────────────────────────────


def parse_tasks(text: str) -> list[Category]:
    cats = []
    cur: Optional[Category] = None
    for line in text.splitlines():
        line = line.rstrip()
        if not line:
            continue
        if line.startswith("## "):
            cur = Category(name=line[3:].strip())
            cats.append(cur)
        elif line.startswith("[ ] ") or line.startswith("[x] "):
            if cur is None:
                cur = Category(name="Uncategorized")
                cats.append(cur)
            done = line.startswith("[x]")
            content = line[4:].strip()
            done_date = None
            m = re.search(r"@done\((\d{4}-\d{2}-\d{2})\)", content)
            if m:
                done_date = m.group(1)
                content = content.replace(m.group(0), "").strip()
            priority = 3
            pm = re.search(r"@p\((\d)\)", content)
            if pm:
                priority = int(pm.group(1))
                content = content.replace(pm.group(0), "").strip()
            parts = [p.strip() for p in content.split("|")]
            t = Task(
                description=parts[0],
                due_date=parts[1] if len(parts) > 1 and parts[1] else None,
                description_long=(parts[2] if len(parts) > 2 and parts[2] else None),
                done=done,
                done_date=done_date,
                priority=priority,
            )
            cur.tasks.append(t)
    if not cats:
        cats.append(Category(name="General"))
    return cats


def serialize(cats: list[Category]) -> str:
    lines = []
    for cat in cats:
        lines.append(f"## {cat.name}")
        for t in cat.tasks:
            lines.append(t.to_line())
        lines.append("")
    return "\n".join(lines).strip() + "\n"


def load() -> list[Category]:
    if not TASKS_FILE.exists():
        return [Category(name="General")]
    text = TASKS_FILE.read_text(encoding="utf-8")
    return parse_tasks(text)


def save(cats: list[Category]):
    TASKS_FILE.parent.mkdir(parents=True, exist_ok=True)
    TASKS_FILE.write_text(serialize(cats), encoding="utf-8")


# ── Archive Logic ───────────────────────────────────────────────────────────


def archive_tasks(cats: list[Category]):
    today = date.today().isoformat()
    archive_cat = None
    others = []
    for c in cats:
        if c.name == "Archive":
            archive_cat = c
        else:
            others.append(c)
    if archive_cat is None:
        archive_cat = Category(name="Archive")
        cats.append(archive_cat)
    for c in others:
        keep = []
        old = []
        for t in c.tasks:
            if t.done:
                if t.done_date == today:
                    keep.append(t)
                else:
                    old.append(t)
            else:
                keep.append(t)
        c.tasks = keep
        archive_cat.tasks.extend(old)


# ── Sorting ─────────────────────────────────────────────────────────────────


def sort_tasks(tasks: list):
    today_str = date.today().isoformat()
    tasks.sort(
        key=lambda t: (
            t.done,
            t.priority,
            t.due_date if t.due_date else "9999-99-99",
            t.description.lower(),
        )
    )


# ── Priority ────────────────────────────────────────────────────────────────

PRIO_ICONS = {1: "\u25c6", 2: "\u25c6", 3: "\u2013", 4: "\u25cb", 5: "\u25cb"}
PRIO_COLORS = {1: 5, 2: 6, 4: 7, 5: 8}  # color pair, 3=default


def prio_icon(t: Task) -> str:
    return PRIO_ICONS.get(t.priority, "\u2013")


def prio_color(t: Task) -> int:
    return PRIO_COLORS.get(t.priority, 0)


# ── Due Status ──────────────────────────────────────────────────────────────


def due_status(t: Task) -> tuple[Optional[str], Optional[int]]:
    if not t.due_date or t.done:
        return (None, None)
    try:
        due = date.fromisoformat(t.due_date)
    except ValueError:
        return (None, None)
    days = (due - date.today()).days
    if days < 0:
        return ("OVERDUE", 5)
    elif days == 0:
        return ("TODAY", 6)
    elif days <= 7:
        return ("WEEK", 7)
    return (None, None)


# ── Date Spinner Helpers ────────────────────────────────────────────────────


def date_spinner_next(current: str, days: int) -> str:
    if not current:
        d = date.today()
    else:
        try:
            d = date.fromisoformat(current)
        except ValueError:
            d = date.today()
    d += timedelta(days=days)
    return d.isoformat()


def date_spinner_month(current: str, months: int) -> str:
    if not current:
        d = date.today()
    else:
        try:
            d = date.fromisoformat(current)
        except ValueError:
            d = date.today()
    month = d.month + months
    year = d.year
    while month > 12:
        month -= 12
        year += 1
    while month < 1:
        month += 12
        year -= 1
    max_day = calendar.monthrange(year, month)[1]
    day = min(d.day, max_day)
    return f"{year:04d}-{month:02d}-{day:02d}"


# ── Utilities ───────────────────────────────────────────────────────────────


def open_kwrite():
    subprocess.Popen(
        ["kwrite", str(TASKS_FILE)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def draw_title(stdscr, text: str, hint: str = ""):
    h, w = stdscr.getmaxyx()
    bar = f" {text}"
    if hint:
        bar += f"  {hint}"
    bar = bar.ljust(w - 1)
    stdscr.attron(curses.color_pair(1) | curses.A_BOLD)
    stdscr.addstr(0, 0, bar[: w - 1])
    stdscr.attroff(curses.color_pair(1) | curses.A_BOLD)


def draw_status(stdscr, text: str):
    h, w = stdscr.getmaxyx()
    bar = f" {text}".ljust(w - 1)
    stdscr.attron(curses.color_pair(1))
    stdscr.addstr(h - 1, 0, bar[: w - 1])
    stdscr.attroff(curses.color_pair(1))


def count_undone(tasks: list) -> int:
    return sum(1 for t in tasks if not t.done)


# ── Task Form Popup ─────────────────────────────────────────────────────────


def task_form_popup(stdscr, cats: list, cat, initial_input: str) -> bool:
    h, w = stdscr.getmaxyx()
    if h < 15 or w < 50:
        return False

    parts = [p.strip() for p in initial_input.split("|")] if initial_input else [""]
    task_text = parts[0]
    priority = 3
    due = ""
    desc = ""

    if len(parts) >= 4:
        if parts[1].isdigit() and 1 <= int(parts[1]) <= 5:
            priority = int(parts[1])
        due = parts[2]
        desc = parts[3]
    elif len(parts) == 3:
        if parts[1].isdigit() and 1 <= int(parts[1]) <= 5:
            priority = int(parts[1])
            due = parts[2]
        else:
            due = parts[1]
            desc = parts[2]
    elif len(parts) == 2:
        if parts[1].isdigit() and 1 <= int(parts[1]) <= 5:
            priority = int(parts[1])
        else:
            due = parts[1]

    fields = [task_text, str(priority), due, desc]
    cur = 0
    editing = None

    pw = min(56, w - 4)
    ph = 13
    px = (w - pw) // 2
    py = max(1, (h - ph) // 2)

    while True:
        # Box
        tl = "\u250c" + "\u2500" * (pw - 2) + "\u2510"
        bl = "\u2514" + "\u2500" * (pw - 2) + "\u2518"
        stdscr.addstr(py, px, tl[: w - px])
        for yy in range(py + 1, py + ph - 1):
            if yy < h:
                stdscr.addstr(yy, px, "\u2502")
                if px + pw - 1 < w:
                    stdscr.addstr(yy, px + pw - 1, "\u2502")
        stdscr.addstr(py + ph - 1, px, bl[: w - px])

        # Title
        title = " Add Task "
        tx = px + (pw - len(title)) // 2
        stdscr.attron(curses.color_pair(1) | curses.A_BOLD)
        stdscr.addstr(py, tx, title)
        stdscr.attroff(curses.color_pair(1) | curses.A_BOLD)

        labels = ["Task:", "Prio:", "Due:", "Desc:"]
        for i, label in enumerate(labels):
            yy = py + 2 + i
            stdscr.addstr(yy, px + 2, label)
            vx = px + 8
            vw = pw - 10
            v = fields[i]

            is_act = i == cur and editing is None
            is_edt = i == cur and editing == i
            hl = 1 if is_edt else (2 if is_act else 0)

            def draw_with(use_cp, text, bold=False):
                a = 0
                if use_cp:
                    a = curses.color_pair(use_cp)
                if bold:
                    a |= curses.A_BOLD
                if a:
                    stdscr.attron(a)
                stdscr.addstr(yy, vx, text)
                if a:
                    stdscr.attroff(a)

            if i == 0:
                draw_with(hl, v.ljust(vw)[:vw])
            elif i == 1:
                p = int(v) if v.isdigit() else 3
                bar = "\u25a0" * p + "\u25a1" * (5 - p)
                cp = prio_color(Task("", priority=p))
                use = cp if cp else hl
                draw_with(use, f"[{bar}] {p}/5")
            elif i == 2:
                ds = v if v else " YYYY-MM-DD "
                if v:
                    _, dc = due_status(Task("", due_date=v))
                    use = dc if dc else hl
                    draw_with(use, ds.ljust(vw)[:vw], bold=bool(dc))
                else:
                    draw_with(hl, ds.ljust(vw)[:vw])
            elif i == 3:
                draw_with(hl, v.ljust(vw)[:vw])

        # Hint line
        if editing == 1:
            hint = "[\u2190\u2192] Prio  [\u2191\u2193/Enter/Tab] Done  [Esc] Cancel"
        elif editing == 2:
            hint = "[\u2191\u2193] Day  [PgUp/PgDn] Month  [\u2190\u2192/Enter/Tab] Done  [Esc] Cancel"
        else:
            hint = "[\u2191\u2193] Field  [Enter/\u2192] Edit  [Tab] Next  "
            if cur in (0, 3):
                hint += "[Enter] Add  "
            hint += "[Esc] Cancel"
        stdscr.addstr(py + ph - 2, px + 2, hint[: pw - 4])

        stdscr.refresh()

        key = stdscr.getch()

        # ── Resize ──
        if key == curses.KEY_RESIZE:
            h, w = stdscr.getmaxyx()
            if h < 15 or w < 50:
                return False
            pw = min(56, w - 4)
            px = (w - pw) // 2
            py = max(1, (h - ph) // 2)
            continue

        # ── Editing mode (inside prio or date) ──
        if editing is not None:
            if key in (10, 13, curses.KEY_ENTER, 9):
                editing = None
            if editing is None:
                continue
            if editing == 1:  # Priority
                if key == curses.KEY_LEFT:
                    p = int(fields[1]) if fields[1].isdigit() else 3
                    fields[1] = str(max(1, p - 1))
                elif key == curses.KEY_RIGHT:
                    p = int(fields[1]) if fields[1].isdigit() else 3
                    fields[1] = str(min(5, p + 1))
                elif key in (curses.KEY_UP, curses.KEY_DOWN):
                    editing = None
            elif editing == 2:  # Due
                if key == curses.KEY_UP:
                    fields[2] = date_spinner_next(fields[2], 1)
                elif key == curses.KEY_DOWN:
                    fields[2] = date_spinner_next(fields[2], -1)
                elif key in (curses.KEY_LEFT, curses.KEY_RIGHT):
                    editing = None
                elif key == curses.KEY_PPAGE:
                    fields[2] = date_spinner_month(fields[2], 1)
                elif key == curses.KEY_NPAGE:
                    fields[2] = date_spinner_month(fields[2], -1)
            elif key == 27:
                if editing is not None:
                    editing = None
                else:
                    return False
            continue

        # ── Navigation mode ──
        if key == 27:
            return False
        elif key in (10, 13, curses.KEY_ENTER):
            if cur in (1, 2):
                editing = cur
            else:
                t = fields[0].strip()
                if t:
                    prio = int(fields[1]) if fields[1].isdigit() else 3
                    d = fields[2].strip() or None
                    if d:
                        try:
                            date.fromisoformat(d)
                        except ValueError:
                            d = None
                    de = fields[3].strip() or None
                    cat.tasks.append(
                        Task(
                            description=t,
                            due_date=d,
                            description_long=de,
                            priority=prio,
                        )
                    )
                    save(cats)
                    return True
        elif key in (curses.KEY_RIGHT, 9):  # Right or Tab
            if cur in (1, 2):
                editing = cur
            else:
                cur = (cur + 1) % 4
        elif key == curses.KEY_BTAB:
            cur = (cur - 1) % 4
        elif key == curses.KEY_UP:
            cur = (cur - 1) % 4
        elif key == curses.KEY_DOWN:
            cur = (cur + 1) % 4
        elif key in (8, 127, curses.KEY_BACKSPACE):
            if cur in (0, 3):
                fields[cur] = fields[cur][:-1]
            elif cur == 2:
                fields[cur] = fields[cur][:-1]
        elif 32 <= key <= 126:
            if cur in (0, 3):
                fields[cur] += chr(key)
            elif cur == 1 and chr(key).isdigit():
                p = int(chr(key))
                if 1 <= p <= 5:
                    fields[1] = chr(key)
            elif cur == 2:
                fields[cur] += chr(key)
    return False


# ── Screens ─────────────────────────────────────────────────────────────────


def category_screen(stdscr) -> Optional[str]:
    """Show category list. Return selected name or None to quit."""
    curses.curs_set(0)
    cats = load()
    archive_tasks(cats)
    save(cats)
    cats = load()

    filt = ""
    sel: Optional[int] = 0

    def clamp_sel():
        nonlocal sel
        if filtered:
            if sel is not None and sel >= len(filtered):
                sel = len(filtered) - 1
        else:
            sel = None

    while True:
        h, w = stdscr.getmaxyx()
        stdscr.erase()
        draw_title(stdscr, "todo - Categories", "[^Q] Quit  [^E] Kwrite")

        filtered = [c for c in cats if filt.lower() in c.name.lower()]
        clamp_sel()

        body_h = h - 3
        off = max(0, (sel if sel is not None else 0) - body_h + 1)
        for i, c in enumerate(filtered[off : off + body_h]):
            y = 1 + i
            undone = count_undone(c.tasks)
            line = f"  {c.name}"
            cnt = f"({undone})"
            pad = w - len(line) - len(cnt) - 2
            if pad > 0:
                line += " " * pad + cnt
            if sel is not None and i + off == sel:
                stdscr.attron(curses.color_pair(2))
                stdscr.addstr(y, 0, line[: w - 1])
                stdscr.attroff(curses.color_pair(2))
            else:
                stdscr.addstr(y, 0, line[: w - 1])

        if not filtered and filt:
            hint = " (no match — press Enter to create)"
            if len(filt) + len(hint) < w:
                stdscr.addstr(min(h - 4, 2), 0, hint, curses.A_DIM)

        label = " Filter: "
        stdscr.addstr(h - 2, 0, label)
        stdscr.addstr(h - 2, len(label), filt)
        draw_status(
            stdscr,
            "[↑↓] Nav  [Enter/\u2192] Open  [\u2190] Quit  [^A] New  [^D] Del  [^E] Kwrite",
        )

        stdscr.refresh()

        key = stdscr.getch()

        if key == curses.KEY_RESIZE:
            pass
        elif key in (curses.KEY_UP,):
            if filtered:
                if sel is None:
                    sel = len(filtered) - 1
                elif sel == 0:
                    sel = None
                else:
                    sel -= 1
        elif key in (curses.KEY_DOWN,):
            if filtered:
                if sel is None:
                    sel = 0
                elif sel == len(filtered) - 1:
                    sel = None
                else:
                    sel += 1
        elif key in (10, 13, curses.KEY_ENTER, curses.KEY_RIGHT):
            if sel is not None and filtered:
                return filtered[sel].name
            elif filt:
                cats.append(Category(name=filt))
                save(cats)
                return filt
        elif key == curses.KEY_LEFT:
            return None
        elif key == 27:
            if filt:
                filt = ""
                sel = 0 if filtered else None
            else:
                return None
        elif key == 1:  # Ctrl+A — add new category
            curses.curs_set(1)
            curses.echo()
            stdscr.addstr(h - 2, 0, " New name: ".ljust(w - 1))
            stdscr.refresh()
            raw = stdscr.getstr(h - 2, 11, 50)
            curses.noecho()
            curses.curs_set(0)
            name = raw.decode("utf-8", errors="replace").strip()
            if name:
                cats.append(Category(name=name))
                save(cats)
                return name
        elif key == 5:  # Ctrl+E — kwrite
            open_kwrite()
        elif key == 4:  # Ctrl+D — delete category
            if sel is not None and filtered and len(cats) > 1:
                name = filtered[sel].name
                for j, c in enumerate(cats):
                    if c.name == name:
                        del cats[j]
                        break
                save(cats)
                if filtered and sel >= len(filtered):
                    sel = len(filtered) - 1
        elif key == 9:  # Tab — auto-complete filter
            if filt:
                matches = [
                    c.name for c in cats if c.name.lower().startswith(filt.lower())
                ]
                if matches:
                    filt = matches[0]
                    sel = 0
        elif key in (8, 127, curses.KEY_BACKSPACE):
            filt = filt[:-1]
            if filtered and sel is None:
                sel = 0
            else:
                clamp_sel()
        elif key in (17, 3):  # Ctrl+Q or Ctrl+C
            return None
        elif 32 <= key <= 126:
            filt += chr(key)
            if filtered and sel is None:
                sel = 0


def task_screen(stdscr, category_name: str):
    """Show tasks for a category. Return when done."""
    curses.curs_set(0)
    cats = load()
    cat = next((c for c in cats if c.name == category_name), None)
    if cat is None:
        return

    sort_tasks(cat.tasks)
    sel: Optional[int] = 0
    inp = ""
    running = True

    while running:
        h, w = stdscr.getmaxyx()
        if h < 4 or w < 20:
            stdscr.erase()
            stdscr.addstr(0, 0, "Terminal too small")
            stdscr.refresh()
            stdscr.getch()
            continue

        stdscr.erase()
        draw_title(stdscr, f"todo - {cat.name}", "[^Q] Back  [^E] Kwrite")

        tasks = cat.tasks
        if sel is not None and sel >= len(tasks):
            sel = max(0, len(tasks) - 1) if tasks else None

        body_h = h - 3
        off = max(0, (sel if sel is not None else 0) - body_h + 2)

        undone = count_undone(tasks)
        header = f"  {undone}/{len(tasks)} undone"
        stdscr.addstr(1, 0, header[: w - 1])

        for i, t in enumerate(tasks[off : off + body_h - 1]):
            y = 2 + i
            idx = i + off

            pre = "[x]" if t.done else "[ ]"
            icon = prio_icon(t) if not t.done else " "
            name = t.description
            due_part = f" | {t.due_date}" if t.due_date else ""
            label, dcolor = due_status(t)

            line = f"  {pre} {icon} {name}{due_part}"
            if len(line) > w - 1:
                line = line[: w - 4] + "..."

            if sel is not None and idx == sel:
                stdscr.attron(curses.color_pair(2))
                stdscr.addstr(y, 0, line[: w - 1])
                stdscr.attroff(curses.color_pair(2))
            elif t.done:
                stdscr.attron(curses.A_DIM)
                stdscr.addstr(y, 0, line[: w - 1])
                stdscr.attroff(curses.A_DIM)
            else:
                cp = prio_color(t)
                attr = 0
                if t.priority == 1:
                    attr = curses.A_BOLD
                elif t.priority == 5:
                    attr = curses.A_DIM
                use = (curses.color_pair(cp) if cp else 0) | attr
                if use:
                    stdscr.attron(use)
                stdscr.addstr(y, 0, line[: w - 1])
                if use:
                    stdscr.attroff(use)

            # Due label right-aligned
            if label and dcolor and not t.done:
                lx = w - len(label) - 2
                if lx > len(line) + 1 and (sel is None or idx != sel):
                    stdscr.attron(curses.color_pair(dcolor) | curses.A_BOLD)
                    stdscr.addstr(y, lx, f" {label}")
                    stdscr.attroff(curses.color_pair(dcolor) | curses.A_BOLD)

        # Input bar
        prompt = "> "
        if inp:
            stdscr.addstr(h - 2, 0, prompt)
            stdscr.addstr(h - 2, len(prompt), inp)
        elif sel is not None and sel < len(tasks):
            stdscr.addstr(
                h - 2,
                0,
                "  [Tab] Form  [Enter] Toggle  type to add",
                curses.A_DIM,
            )
        else:
            stdscr.addstr(h - 2, 0, prompt)

        draw_status(
            stdscr,
            "[↑↓] Nav  [Tab] Add form  [Enter] Toggle/Add  [^D] Del  [\u2190] Back",
        )

        stdscr.refresh()

        key = stdscr.getch()

        if key == curses.KEY_RESIZE:
            pass
        elif key == curses.KEY_LEFT:
            running = False
        elif key in (curses.KEY_UP,):
            if tasks:
                if sel is None:
                    sel = len(tasks) - 1
                elif sel == 0:
                    sel = None
                else:
                    sel -= 1
        elif key in (curses.KEY_DOWN,):
            if tasks:
                if sel is None:
                    sel = 0
                elif sel == len(tasks) - 1:
                    sel = None
                else:
                    sel += 1
        elif key == 9:  # Tab — open form popup
            if task_form_popup(stdscr, cats, cat, inp):
                sort_tasks(cat.tasks)
                inp = ""
                sel = None
        elif key in (10, 13, curses.KEY_ENTER):
            if inp:
                parts = [p.strip() for p in inp.split("|")]
                t = Task(description=parts[0])
                idx = 1
                if len(parts) > idx and parts[idx]:
                    t.due_date = parts[idx]
                    idx += 1
                if len(parts) > idx and parts[idx]:
                    if parts[idx].isdigit() and 1 <= int(parts[idx]) <= 5:
                        t.priority = int(parts[idx])
                    else:
                        t.description_long = parts[idx]
                    idx += 1
                if len(parts) > idx and parts[idx]:
                    if parts[idx].isdigit() and 1 <= int(parts[idx]) <= 5:
                        t.priority = int(parts[idx])
                cat.tasks.append(t)
                sort_tasks(cat.tasks)
                save(cats)
                inp = ""
                sel = None
            else:
                if sel is not None and sel < len(tasks):
                    t = tasks[sel]
                    t.done = not t.done
                    t.done_date = date.today().isoformat() if t.done else None
                    save(cats)
        elif key == 4:  # Ctrl+D — delete task
            if not inp and sel is not None and sel < len(tasks):
                del tasks[sel]
                save(cats)
                if sel >= len(tasks):
                    sel = max(0, len(tasks) - 1) if tasks else None
        elif key == 5:  # Ctrl+E — kwrite
            open_kwrite()
        elif key == 27:  # Esc
            running = False
        elif key in (8, 127, curses.KEY_BACKSPACE):
            inp = inp[:-1]
        elif key == 21:  # Ctrl+U — clear input
            inp = ""
        elif key in (17, 3):  # Ctrl+Q or Ctrl+C
            running = False
        elif 32 <= key <= 126:
            inp += chr(key)


# ── Main ─────────────────────────────────────────────────────────────────────


def main(stdscr):
    try:
        if curses.has_colors():
            curses.start_color()
            try:
                curses.use_default_colors()
            except curses.error:
                pass
            curses.init_pair(1, curses.COLOR_WHITE, curses.COLOR_BLUE)
            curses.init_pair(2, curses.COLOR_BLACK, curses.COLOR_WHITE)
            curses.init_pair(3, curses.COLOR_GREEN, -1)
            curses.init_pair(4, curses.COLOR_YELLOW, -1)
            curses.init_pair(5, curses.COLOR_RED, -1)
            curses.init_pair(6, curses.COLOR_YELLOW, -1)
            curses.init_pair(7, curses.COLOR_CYAN, -1)
            curses.init_pair(8, curses.COLOR_WHITE, -1)
            curses.init_pair(9, curses.COLOR_WHITE, curses.COLOR_BLUE)
    except curses.error:
        pass
    curses.set_escdelay(25)
    stdscr.keypad(True)

    while True:
        try:
            result = category_screen(stdscr)
            if result is None:
                break
            task_screen(stdscr, result)
        except curses.error:
            break


if __name__ == "__main__":
    curses.wrapper(main)
