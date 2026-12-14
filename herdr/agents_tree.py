"""Collapsible mouse-interactive Agents Tree panel for Herdr TUI."""

from __future__ import annotations

import argparse
import codecs
import ctypes
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import time
import traceback
from pathlib import Path

if os.name == "nt":
    from ctypes import wintypes
else:
    import select
    import termios
    import tty


def _default_herdr_dir() -> Path:
    if os.name == "nt":
        appdata = os.environ.get("APPDATA")
        if appdata:
            return Path(appdata) / "herdr"
    else:
        xdg = os.environ.get("XDG_CONFIG_HOME")
        cfg_root = Path(xdg) if xdg else (Path.home() / ".config")
        return cfg_root / "herdr"
    return Path(__file__).resolve().parent


def _detect_herdr_exe() -> str | None:
    found = shutil.which("herdr")
    if found:
        return found
    if os.name == "nt":
        releases_dir = Path.home() / ".herdr" / "packages" / "standalone" / "releases"
        if releases_dir.is_dir():
            candidates = sorted(releases_dir.glob("*/herdr.exe"), reverse=True)
            if candidates:
                return str(candidates[0])
    return None


HERDR_DIR = _default_herdr_dir()
STATE_FILE = HERDR_DIR / ".agents-tree-state.json"
SUBAGENTS_FILE = HERDR_DIR / ".agents-subagents.json"
ERROR_LOG = HERDR_DIR / ".agents-tree-error.log"
PYTHON_EXE = sys.executable or "python"

ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
SGR_MOUSE_RE = re.compile(r"^\x1b\[<(\d+);(\d+);(\d+)([Mm])")

RST = "\x1b[0m"
BOLD = "\x1b[1m"
FG_TEXT = "\x1b[38;2;228;230;235m"
FG_SUB = "\x1b[38;2;152;157;168m"
FG_LINE = "\x1b[38;2;82;86;99m"
FG_ACCENT = "\x1b[38;2;196;202;212m"
FG_BLUE = "\x1b[38;2;138;166;201m"
FG_GREEN = "\x1b[38;2;134;184;154m"
FG_YELLOW = "\x1b[38;2;212;184;124m"
FG_RED = "\x1b[38;2;217;124;130m"
FG_CYAN = "\x1b[38;2;127;181;181m"
BG_SEL = "\x1b[48;2;38;40;46m"

AGENT_STYLES: dict[str, tuple[str, str]] = {
    "agy": ("✦ agy", "\x1b[38;2;203;166;247m"),
    "codex": ("󰚩 codex", "\x1b[38;2;134;184;154m"),
    "claude": ("✻ claude", "\x1b[38;2;207;156;120m"),
    "opencode": (" opencode", "\x1b[38;2;137;220;235m"),
    "gemini": ("󰊭 gemini", "\x1b[38;2;138;166;201m"),
    "cursor": ("󰆿 cursor", "\x1b[38;2;179;155;200m"),
}

STATUS_GLYPHS: dict[str, tuple[str, str]] = {
    "working": ("●", FG_GREEN),
    "blocked": ("●", FG_RED),
    "idle": ("●", FG_YELLOW),
    "unknown": ("○", FG_LINE),
}

SHELL_TITLE_RE = re.compile(r"(pwsh|powershell|cmd|bash|zsh|sh)(\.exe)?$", re.IGNORECASE)

if os.name == "nt":
    class _COORD(ctypes.Structure):
        _fields_ = [("X", wintypes.SHORT), ("Y", wintypes.SHORT)]

    class _SMALL_RECT(ctypes.Structure):
        _fields_ = [
            ("Left", wintypes.SHORT), ("Top", wintypes.SHORT),
            ("Right", wintypes.SHORT), ("Bottom", wintypes.SHORT),
        ]

    class _CONSOLE_SCREEN_BUFFER_INFO(ctypes.Structure):
        _fields_ = [
            ("dwSize", _COORD),
            ("dwCursorPosition", _COORD),
            ("wAttributes", wintypes.WORD),
            ("srWindow", _SMALL_RECT),
            ("dwMaximumWindowSize", _COORD),
        ]

    class _KEY_EVENT_RECORD(ctypes.Structure):
        _fields_ = [
            ("bKeyDown", wintypes.BOOL),
            ("wRepeatCount", wintypes.WORD),
            ("wVirtualKeyCode", wintypes.WORD),
            ("wVirtualScanCode", wintypes.WORD),
            ("UnicodeChar", wintypes.WCHAR),
            ("dwControlKeyState", wintypes.DWORD),
        ]

    class _MOUSE_EVENT_RECORD(ctypes.Structure):
        _fields_ = [
            ("dwMousePosition", _COORD),
            ("dwButtonState", wintypes.DWORD),
            ("dwControlKeyState", wintypes.DWORD),
            ("dwEventFlags", wintypes.DWORD),
        ]

    class _EVENT_UNION(ctypes.Union):
        _fields_ = [("KeyEvent", _KEY_EVENT_RECORD), ("MouseEvent", _MOUSE_EVENT_RECORD)]

    class _INPUT_RECORD(ctypes.Structure):
        _fields_ = [("EventType", wintypes.WORD), ("Event", _EVENT_UNION)]


def _run(args: list[str], timeout: float = 8.0) -> subprocess.CompletedProcess[str]:
    kwargs: dict = {
        "stdin": subprocess.DEVNULL,
        "capture_output": True,
        "text": True,
        "encoding": "utf-8",
        "errors": "replace",
        "timeout": timeout,
    }
    if os.name == "nt":
        kwargs["creationflags"] = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    try:
        return subprocess.run(args, **kwargs)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(args, 124, "", "command timed out")


def _herdr_json(hb: str, args: list[str]) -> dict:
    res = _run([hb, *args])
    if res.returncode != 0:
        raise RuntimeError(res.stderr.strip() or res.stdout.strip() or f"herdr exited {res.returncode}")
    return json.loads(res.stdout)


def _load_state() -> dict:
    if not STATE_FILE.exists():
        return {"panes": {}, "collapsed": {}}
    try:
        data = json.loads(STATE_FILE.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            return {"panes": {}, "collapsed": {}}
        if not isinstance(data.get("panes"), dict):
            data["panes"] = {}
        if not isinstance(data.get("collapsed"), dict):
            data["collapsed"] = {}
        return data
    except (OSError, json.JSONDecodeError):
        return {"panes": {}, "collapsed": {}}


def _save_state(state: dict) -> None:
    STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
    STATE_FILE.write_text(json.dumps(state, indent=2), encoding="utf-8")


def _load_subagents() -> dict:
    if not SUBAGENTS_FILE.exists():
        return {}
    try:
        data = json.loads(SUBAGENTS_FILE.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def _term_size() -> tuple[int, int]:
    if os.name == "nt":
        try:
            k32 = ctypes.windll.kernel32
            h_out = k32.GetStdHandle(-11)
            info = _CONSOLE_SCREEN_BUFFER_INFO()
            if k32.GetConsoleScreenBufferInfo(h_out, ctypes.byref(info)):
                w = info.srWindow.Right - info.srWindow.Left + 1
                h = info.srWindow.Bottom - info.srWindow.Top + 1
                if w > 0 and h > 0:
                    return w, h
        except Exception:
            pass
    else:
        for stream in (sys.stdout, sys.stdin):
            try:
                sz = os.get_terminal_size(stream.fileno())
                if sz.columns > 0 and sz.lines > 0:
                    return sz.columns, sz.lines
            except OSError:
                pass
    sz = shutil.get_terminal_size((28, 36))
    return max(1, sz.columns), max(1, sz.lines)


def _clip(text: str, width: int) -> str:
    if width <= 0:
        return ""
    if len(text) <= width:
        return text
    return text[: max(0, width - 1)] + "…" if width >= 2 else text[:width]


def _clip_ansi(text: str, width: int) -> str:
    out: list[str] = []
    vis = 0
    pos = 0
    for m in ANSI_RE.finditer(text):
        chunk = text[pos : m.start()]
        if chunk and vis < width:
            take = min(len(chunk), width - vis)
            out.append(chunk[:take])
            vis += take
        out.append(m.group(0))
        pos = m.end()
    tail = text[pos:]
    if tail and vis < width:
        out.append(tail[: width - vis])
    out.append(RST)
    return "".join(out)


def _find_pane_layout(snapshot: dict, tab_id: str, pane_id: str) -> tuple[int, int] | None:
    for lay in snapshot.get("layouts", []):
        if lay.get("tab_id") != tab_id:
            continue
        area_w = lay.get("area", {}).get("width", 0)
        for p in lay.get("panes", []):
            if p.get("pane_id") == pane_id:
                return p.get("rect", {}).get("width", 0), area_w
    return None


def _shrink_left_pane(hb: str, tab_id: str, pane_id: str) -> None:
    snap = _herdr_json(hb, ["api", "snapshot"]).get("result", {}).get("snapshot", {})
    dims = _find_pane_layout(snap, tab_id, pane_id)
    if not dims:
        return
    rect_w, area_w = dims
    target_max = min(32, max(24, int(area_w * 0.24)))
    if area_w <= 0 or rect_w <= target_max:
        return
    _run([hb, "pane", "resize", "--pane", pane_id, "--direction", "left", "--amount", "0.18"])


def _clean_panel_name(pane: dict, tab_map: dict[str, dict], ws_label: str, agent_key: str) -> str:
    label = (pane.get("label") or "").strip()
    if label and label.lower() != agent_key.lower():
        return label
    tab_id = pane.get("tab_id") or ""
    tab = tab_map.get(tab_id, {})
    tab_label = (tab.get("label") or "").strip()
    if tab_label and tab_label.lower() != agent_key.lower():
        return tab_label
    title = (pane.get("terminal_title_stripped") or pane.get("terminal_title") or "").strip()
    if title and title != ws_label and title.lower() != agent_key.lower() and not SHELL_TITLE_RE.search(title):
        return title
    if ":" in tab_id:
        return tab_id.split(":", 1)[1]
    return pane.get("pane_id") or "pane"


def _group_agents_by_space(snapshot: dict, agents: list[dict], subagents: dict) -> list[dict]:
    workspaces = sorted(snapshot.get("workspaces", []), key=lambda w: (w.get("number", 9999), w.get("workspace_id", "")))
    tab_map = {t["tab_id"]: t for t in snapshot.get("tabs", []) if t.get("tab_id")}
    pane_map = {p["pane_id"]: p for p in snapshot.get("panes", []) if p.get("pane_id")}

    if not agents:
        agents = [p for p in snapshot.get("panes", []) if p.get("agent")]

    by_ws: dict[str, list[dict]] = {}
    for ag in agents:
        pid = ag.get("pane_id")
        if not pid:
            continue
        merged = dict(pane_map.get(pid, {}))
        merged.update(ag)
        ws_id = merged.get("workspace_id") or ""
        by_ws.setdefault(ws_id, []).append(merged)

    groups: list[dict] = []
    seen_ws: set[str] = set()

    def build_group(ws_id: str, label: str, focused: bool, raw_items: list[dict]) -> dict:
        items: list[dict] = []
        for it in raw_items:
            pid = it["pane_id"]
            agent_key = (it.get("agent") or "agent").strip()
            default_label, color = AGENT_STYLES.get(agent_key.lower(), (f"󰚩 {agent_key}", FG_BLUE))
            disp = (it.get("display_agent") or "").strip() or default_label
            sub = subagents.get(pid) if isinstance(subagents.get(pid), dict) else None
            items.append({
                "pane_id": pid,
                "agent": agent_key,
                "display_agent": disp,
                "color": color,
                "status": (it.get("agent_status") or "unknown").lower(),
                "focused": bool(it.get("focused")),
                "panel": _clean_panel_name(it, tab_map, label, agent_key),
                "subagent": sub,
            })
        return {
            "workspace_id": ws_id,
            "label": label or ws_id or "workspace",
            "focused": focused,
            "agents": items,
        }

    for ws in workspaces:
        ws_id = ws.get("workspace_id") or ""
        seen_ws.add(ws_id)
        groups.append(build_group(ws_id, ws.get("label") or ws_id, bool(ws.get("focused")), by_ws.get(ws_id, [])))

    for ws_id, raw_items in by_ws.items():
        if ws_id not in seen_ws:
            groups.append(build_group(ws_id, ws_id or "other", False, raw_items))

    return groups


def _build_rows(groups: list[dict], collapsed_map: dict[str, bool]) -> list[dict]:
    rows: list[dict] = []
    for g in groups:
        ws_id = g["workspace_id"]
        agents = g["agents"]
        is_collapsed = collapsed_map[ws_id] if ws_id in collapsed_map else (len(agents) == 0)
        rows.append({
            "kind": "space",
            "workspace_id": ws_id,
            "label": g["label"],
            "count": len(agents),
            "collapsed": is_collapsed,
            "focused": g["focused"],
        })
        if is_collapsed:
            continue
        if not agents:
            rows.append({"kind": "empty", "workspace_id": ws_id})
            continue
        for ag in agents:
            rows.append({"kind": "agent", "workspace_id": ws_id, "item": ag})
            if ag.get("subagent"):
                rows.append({"kind": "subagent", "workspace_id": ws_id, "item": ag, "sub": ag["subagent"]})
    return rows


def _load_tree_data(hb: str | None) -> tuple[list[dict], str | None]:
    if not hb:
        return [], "herdr CLI not found"
    try:
        snap = _herdr_json(hb, ["api", "snapshot"]).get("result", {}).get("snapshot", {})
        try:
            agents = _herdr_json(hb, ["agent", "list"]).get("result", {}).get("agents", [])
        except Exception:
            agents = []
        subagents = _load_subagents()
        return _group_agents_by_space(snap, agents, subagents), None
    except Exception as exc:
        return [], str(exc)


def _parse_vt_events(buf: str) -> tuple[list[tuple], str]:
    events: list[tuple] = []
    while buf:
        if not buf.startswith("\x1b"):
            events.append(("KEY", buf[0]))
            buf = buf[1:]
            continue

        m = SGR_MOUSE_RE.match(buf)
        if m:
            btn, col, row, kind = int(m.group(1)), int(m.group(2)) - 1, int(m.group(3)) - 1, m.group(4)
            buf = buf[m.end() :]
            if kind == "M" and (btn & 3) == 0 and (btn & 64) == 0:
                events.append(("CLICK", col, row))
            elif btn == 64:
                events.append(("WHEEL_UP", col, row))
            elif btn == 65:
                events.append(("WHEEL_DOWN", col, row))
            continue

        simple = {
            "\x1b[A": "UP", "\x1b[B": "DOWN", "\x1b[C": "RIGHT", "\x1b[D": "LEFT",
            "\x1b[5~": "PGUP", "\x1b[6~": "PGDN",
        }
        matched = False
        for seq, name in simple.items():
            if buf.startswith(seq):
                events.append(("KEY", name))
                buf = buf[len(seq) :]
                matched = True
                break
        if matched:
            continue

        if len(buf) == 1:
            break
        if buf[1] in ("[", "O") and len(buf) < 20 and not any(c.isalpha() or c == "~" for c in buf[2:]):
            break
        if buf[1] in ("[", "O"):
            end = next((i for i, c in enumerate(buf[2:], 2) if c.isalpha() or c == "~"), None)
            buf = buf[end + 1 :] if end is not None else ""
        else:
            events.append(("KEY", "\x1b"))
            buf = buf[1:]
    return events, buf


class _WinConsoleInput:
    """Win32 console input enabling mouse + VT events."""

    def __init__(self) -> None:
        self._k32 = ctypes.windll.kernel32
        self._h_in = self._k32.GetStdHandle(-10)
        self._h_out = self._k32.GetStdHandle(-11)
        self._orig_in = wintypes.DWORD()
        self._orig_out = wintypes.DWORD()
        self._vt_buf = ""
        self._active_in = False
        self._active_out = False

    def __enter__(self) -> "_WinConsoleInput":
        if hasattr(sys.stdout, "reconfigure"):
            sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        if self._k32.GetConsoleMode(self._h_out, ctypes.byref(self._orig_out)):
            self._k32.SetConsoleMode(self._h_out, self._orig_out.value | 0x0004)
            self._active_out = True
        if self._k32.GetConsoleMode(self._h_in, ctypes.byref(self._orig_in)):
            new_mode = (self._orig_in.value & ~0x0047) | 0x0298
            self._k32.SetConsoleMode(self._h_in, new_mode)
            self._active_in = True
        sys.stdout.write("\x1b[?1049h\x1b[?25l\x1b[?1000h\x1b[?1006h")
        sys.stdout.flush()
        return self

    def __exit__(self, *_: object) -> None:
        try:
            sys.stdout.write("\x1b[?1006l\x1b[?1000l\x1b[?25h\x1b[?1049l")
            sys.stdout.flush()
        finally:
            if self._active_in:
                self._k32.SetConsoleMode(self._h_in, self._orig_in.value)
            if self._active_out:
                self._k32.SetConsoleMode(self._h_out, self._orig_out.value)

    def poll_events(self, timeout_s: float) -> list[tuple]:
        deadline = time.monotonic() + timeout_s
        out: list[tuple] = []
        count = wintypes.DWORD()
        rec = _INPUT_RECORD()
        vk_map = {
            0x26: "UP", 0x28: "DOWN", 0x25: "LEFT", 0x27: "RIGHT",
            0x21: "PGUP", 0x22: "PGDN", 0x1B: "\x1b", 0x0D: "\r", 0x20: " ",
        }

        while time.monotonic() < deadline:
            if not self._k32.GetNumberOfConsoleInputEvents(self._h_in, ctypes.byref(count)) or count.value == 0:
                if self._vt_buf and time.monotonic() + 0.04 >= deadline:
                    if self._vt_buf == "\x1b":
                        out.append(("KEY", "\x1b"))
                    self._vt_buf = ""
                    return out
                time.sleep(0.025)
                continue

            read_n = wintypes.DWORD()
            while self._k32.GetNumberOfConsoleInputEvents(self._h_in, ctypes.byref(count)) and count.value > 0:
                if not self._k32.ReadConsoleInputW(self._h_in, ctypes.byref(rec), 1, ctypes.byref(read_n)) or read_n.value == 0:
                    break
                if rec.EventType == 0x0001:
                    ke = rec.Event.KeyEvent
                    if not ke.bKeyDown:
                        continue
                    ch = ke.UnicodeChar
                    if ch and ord(ch) != 0:
                        self._vt_buf += ch
                        parsed, self._vt_buf = _parse_vt_events(self._vt_buf)
                        out.extend(parsed)
                    elif ke.wVirtualKeyCode in vk_map:
                        out.append(("KEY", vk_map[ke.wVirtualKeyCode]))
                elif rec.EventType == 0x0002:
                    me = rec.Event.MouseEvent
                    col, row = int(me.dwMousePosition.X), int(me.dwMousePosition.Y)
                    if me.dwEventFlags & 0x0004:
                        delta = ctypes.c_int16(me.dwButtonState >> 16).value
                        out.append(("WHEEL_UP" if delta > 0 else "WHEEL_DOWN", col, row))
                    elif (me.dwButtonState & 0x0001) and me.dwEventFlags in (0, 0x0002):
                        out.append(("CLICK", col, row))
            if out:
                return out
        if self._vt_buf == "\x1b":
            out.append(("KEY", "\x1b"))
        self._vt_buf = ""
        return out


class _PosixConsoleInput:
    """POSIX / Linux / WSL raw terminal input with incremental UTF-8 decoder."""

    def __init__(self) -> None:
        self._fd = sys.stdin.fileno()
        self._orig_attr: list | None = None
        self._vt_buf = ""
        self._decoder = codecs.getincrementaldecoder("utf-8")("replace")
        self._prev_sigterm = None
        self._prev_sighup = None

    def _restore(self) -> None:
        try:
            sys.stdout.write("\x1b[?1006l\x1b[?1000l\x1b[?25h\x1b[?1049l")
            sys.stdout.flush()
        except Exception:
            pass
        if self._orig_attr is not None:
            try:
                termios.tcsetattr(self._fd, termios.TCSADRAIN, self._orig_attr)
            except Exception:
                pass
            self._orig_attr = None

    def __enter__(self) -> "_PosixConsoleInput":
        self._orig_attr = termios.tcgetattr(self._fd)
        try:
            tty.setraw(self._fd)
            for sig_name, attr in (("SIGTERM", "_prev_sigterm"), ("SIGHUP", "_prev_sighup")):
                sig = getattr(signal, sig_name, None)
                if sig is not None:
                    setattr(self, attr, signal.signal(sig, lambda *_: sys.exit(0)))
            sys.stdout.write("\x1b[?1049h\x1b[?25l\x1b[?1000h\x1b[?1006h")
            sys.stdout.flush()
        except Exception:
            self._restore()
            raise
        return self

    def __exit__(self, *_: object) -> None:
        self._restore()
        for sig_name, attr in (("SIGTERM", "_prev_sigterm"), ("SIGHUP", "_prev_sighup")):
            sig = getattr(signal, sig_name, None)
            prev = getattr(self, attr)
            if sig is not None and prev is not None:
                signal.signal(sig, prev)

    def poll_events(self, timeout_s: float) -> list[tuple]:
        ready, _, _ = select.select([self._fd], [], [], timeout_s)
        if not ready:
            if self._vt_buf == "\x1b":
                self._vt_buf = ""
                return [("KEY", "\x1b")]
            self._vt_buf = ""
            return []
        raw = os.read(self._fd, 4096)
        if not raw:
            return [("KEY", "q")]
        self._vt_buf += self._decoder.decode(raw)
        events, self._vt_buf = _parse_vt_events(self._vt_buf)
        return events


def cmd_toggle() -> int:
    """Toggle the docked collapsible Agents Tree sidebar in the focused tab."""
    hb = _detect_herdr_exe()
    if not hb:
        return 1
    snap = _herdr_json(hb, ["api", "snapshot"]).get("result", {}).get("snapshot", {})
    focused_tab = snap.get("focused_tab_id")
    focused_pane = snap.get("focused_pane_id")
    if not focused_tab or not focused_pane:
        return 1

    panes = {p["pane_id"]: p for p in snap.get("panes", []) if p.get("tab_id") == focused_tab}
    state = _load_state()
    entry = state["panes"].get(focused_tab)

    if entry and entry.get("pane_id") in panes:
        _run([hb, "pane", "close", entry["pane_id"]])
        state["panes"].pop(focused_tab, None)
        _save_state(state)
        return 0

    target = panes.get(focused_pane)
    cwd = (target or {}).get("cwd") or os.getcwd()
    safe_cwd = cwd.rstrip("\\") if (len(cwd) > 3 and not cwd.endswith(":\\")) else cwd

    split_res = _herdr_json(hb, [
        "pane", "split", focused_pane,
        "--direction", "right", "--ratio", "0.22", "--cwd", safe_cwd, "--focus",
    ])
    new_pane = split_res["result"]["pane"]["pane_id"]
    _run([hb, "pane", "swap", "--source-pane", new_pane, "--target-pane", focused_pane])
    _shrink_left_pane(hb, focused_tab, new_pane)
    _run([hb, "pane", "rename", new_pane, "Agents Tree"])

    state["panes"][focused_tab] = {"pane_id": new_pane, "main_pane_id": focused_pane}
    _save_state(state)

    _run(
        [hb, "pane", "wait-output", "--regex", r"(PS [^>]*>|[>$#%❯] ?$)", "--timeout", "3500", new_pane],
        timeout=5,
    )
    time.sleep(0.2)
    _run([hb, "pane", "send-keys", new_pane, "ctrl+c"], timeout=2)
    time.sleep(0.15)

    script_path = str(Path(__file__).resolve())
    if os.name == "nt":
        py_cmd = f'& "{PYTHON_EXE}"' if " " in PYTHON_EXE else PYTHON_EXE
        script_arg = f'"{script_path}"' if " " in script_path else script_path
        viewer_cmd = f"{py_cmd} {script_arg} view --pane {new_pane}"
    else:
        viewer_cmd = f"{shlex.quote(PYTHON_EXE)} {shlex.quote(script_path)} view --pane {new_pane}"

    _run([hb, "pane", "run", new_pane, viewer_cmd])
    return 0


def cmd_view(pane_id: str | None, auto_close: bool, once: bool) -> int:
    hb = _detect_herdr_exe()
    state = _load_state()
    collapsed_map: dict[str, bool] = state["collapsed"]

    groups: list[dict] = []
    rows: list[dict] = []
    load_err: str | None = None
    last_refresh = 0.0
    sel_idx = 0
    scroll = 0
    follow_sel = True
    flash_msg = ""
    flash_ok = True
    flash_until = 0.0

    def set_flash(ok: bool, msg: str, dur: float = 2.5) -> None:
        nonlocal flash_msg, flash_ok, flash_until
        flash_ok = ok
        flash_msg = msg
        flash_until = time.monotonic() + dur

    def refresh() -> None:
        nonlocal groups, rows, load_err, last_refresh, sel_idx
        new_groups, err = _load_tree_data(hb)
        if err:
            load_err = err
            if not groups:
                rows = []
        else:
            groups = new_groups
            load_err = None
            rows = _build_rows(groups, collapsed_map)
        last_refresh = time.monotonic()
        if rows:
            sel_idx = max(0, min(sel_idx, len(rows) - 1))
        else:
            sel_idx = 0

    def toggle_space(ws_id: str, has_agents: bool) -> None:
        cur = collapsed_map[ws_id] if ws_id in collapsed_map else (not has_agents)
        collapsed_map[ws_id] = not cur
        st = _load_state()
        st["collapsed"] = dict(collapsed_map)
        _save_state(st)
        refresh()

    def focus_agent(target_pane_id: str) -> bool:
        if not hb:
            set_flash(False, "herdr CLI not found")
            return False
        res = _run([hb, "agent", "focus", target_pane_id])
        if res.returncode != 0:
            set_flash(False, res.stderr.strip() or f"focus failed ({res.returncode})")
            return False
        return True

    def sync_logos() -> None:
        helper = Path(__file__).resolve().parent / "herdr_agents.py"
        if not helper.exists():
            set_flash(False, "herdr_agents.py not found")
            return
        res = _run([PYTHON_EXE, str(helper), "sync"], timeout=10.0)
        if res.returncode == 0:
            set_flash(True, "Synced agent logos")
            refresh()
        else:
            set_flash(False, res.stderr.strip() or "sync failed")

    def render(width: int, height: int) -> str:
        nonlocal scroll
        if height < 4:
            return f"\x1b[H{FG_ACCENT}{BOLD} AGENTS{RST}\x1b[K"

        list_h = max(1, height - 3)
        if follow_sel and rows:
            if sel_idx < scroll:
                scroll = sel_idx
            elif sel_idx >= scroll + list_h:
                scroll = sel_idx - list_h + 1
        max_sc = max(0, len(rows) - list_h)
        scroll = max(0, min(scroll, max_sc))

        title_w = max(4, width - 9)
        hdr = f"{FG_ACCENT}{BOLD} {'AGENTS':<{title_w}}{RST}{FG_SUB}[r]{RST} {FG_SUB}[x]{RST}"
        rule = f"{FG_LINE}{'─' * width}{RST}"

        lines: list[str] = []
        if load_err and not rows:
            lines.append(f"{FG_RED} {_clip(load_err, max(1, width - 2))}{RST}")
        elif not rows:
            lines.append(f"{FG_SUB} No spaces found.{RST}")
        else:
            vis_slice = rows[scroll : scroll + list_h]
            for idx, r in enumerate(vis_slice):
                abs_idx = scroll + idx
                is_sel = abs_idx == sel_idx
                bg = BG_SEL if is_sel else ""
                if r["kind"] == "space":
                    arrow = "▸" if r["collapsed"] else "▾"
                    cnt = f"({r['count']})"
                    name_col = FG_TEXT if (r["focused"] or r["count"] > 0) else FG_SUB
                    name_w = max(4, width - 4 - len(cnt) - 1)
                    lines.append(
                        f"{bg}{FG_ACCENT}{BOLD} {arrow} {name_col}{BOLD}{_clip(r['label'], name_w):<{name_w}}{RST}{bg} {FG_SUB}{cnt}{RST}"
                    )
                elif r["kind"] == "empty":
                    lines.append(f"{bg}{FG_LINE}   (no agents){RST}")
                elif r["kind"] == "agent":
                    it = r["item"]
                    dot, dot_col = STATUS_GLYPHS.get(it["status"], ("○", FG_LINE))
                    mark = f"{FG_ACCENT}▎{RST}{bg}" if it["focused"] else " "
                    disp = it["display_agent"]
                    panel = it["panel"]
                    left_text = f"{mark}{dot_col}{dot}{RST}{bg} {it['color']}{BOLD}{disp}{RST}{bg}"
                    used = 1 + 1 + 1 + len(disp) + 1
                    panel_w = max(0, width - used)
                    if panel_w >= 2 and panel:
                        left_text += f" {FG_SUB}{_clip(panel, panel_w)}{RST}"
                    lines.append(left_text)
                elif r["kind"] == "subagent":
                    sub = r["sub"]
                    logo = (sub.get("logo") or "󱙺").strip()
                    sname = (sub.get("name") or "").strip()
                    lines.append(f"{bg}{FG_CYAN}     ↳ {logo} {_clip(sname, max(1, width - 9))}{RST}")

        lines.extend([""] * max(0, list_h - len(lines)))

        if flash_msg and time.monotonic() < flash_until:
            fcol = FG_GREEN if flash_ok else FG_RED
            footer = f"{fcol}{_clip(flash_msg, width)}"
        else:
            footer = f"{FG_SUB}Click:focus/fold s:sync q:close"

        out = ["\x1b[H", _clip_ansi(hdr, width) + "\x1b[K", rule + "\x1b[K"]
        out.extend(_clip_ansi(ln, width) + "\x1b[K" for ln in lines[:list_h])
        out.append(_clip_ansi(footer, width) + "\x1b[K")
        return "\r\n".join(out)

    refresh()
    if once:
        w, h = _term_size()
        sys.stdout.write(render(w, h) + "\n")
        return 0

    con_cls = _WinConsoleInput if os.name == "nt" else _PosixConsoleInput
    try:
        with con_cls() as con:
            running = True
            while running:
                if time.monotonic() - last_refresh >= 1.5:
                    refresh()
                w, h = _term_size()
                sys.stdout.write(render(w, h))
                sys.stdout.flush()

                for ev in con.poll_events(0.5):
                    etype = ev[0]
                    list_h = max(1, h - 3)
                    if etype == "CLICK":
                        col, row = ev[1], ev[2]
                        if row == 0 and col >= w - 5:
                            running = False
                            break
                        if row == 0 and w - 9 <= col < w - 5:
                            refresh()
                            set_flash(True, "Refreshed", 1.2)
                            continue
                        if 2 <= row < 2 + list_h:
                            r_idx = scroll + (row - 2)
                            if 0 <= r_idx < len(rows):
                                sel_idx = r_idx
                                follow_sel = True
                                item_row = rows[r_idx]
                                if item_row["kind"] == "space":
                                    toggle_space(item_row["workspace_id"], item_row["count"] > 0)
                                elif item_row["kind"] in ("agent", "subagent"):
                                    ok = focus_agent(item_row["item"]["pane_id"])
                                    if ok and auto_close:
                                        running = False
                                        break
                    elif etype in ("WHEEL_UP", "WHEEL_DOWN"):
                        step = -3 if etype == "WHEEL_UP" else 3
                        follow_sel = False
                        scroll = max(0, min(max(0, len(rows) - list_h), scroll + step))
                    elif etype == "KEY":
                        k = ev[1]
                        if k in ("q", "Q", "\x1b"):
                            running = False
                            break
                        if k in ("UP", "k") and rows:
                            follow_sel = True
                            sel_idx = max(0, sel_idx - 1)
                        elif k in ("DOWN", "j") and rows:
                            follow_sel = True
                            sel_idx = min(len(rows) - 1, sel_idx + 1)
                        elif k in ("\r", "\n", " "):
                            if 0 <= sel_idx < len(rows):
                                item_row = rows[sel_idx]
                                if item_row["kind"] == "space":
                                    toggle_space(item_row["workspace_id"], item_row["count"] > 0)
                                elif k in ("\r", "\n") and item_row["kind"] in ("agent", "subagent"):
                                    ok = focus_agent(item_row["item"]["pane_id"])
                                    if ok and auto_close:
                                        running = False
                                        break
                        elif k in ("r", "R"):
                            refresh()
                            set_flash(True, "Refreshed", 1.2)
                        elif k in ("s", "S"):
                            sync_logos()
    finally:
        if pane_id and hb:
            st = _load_state()
            for tab_k, info in list(st["panes"].items()):
                if info.get("pane_id") == pane_id:
                    st["panes"].pop(tab_k, None)
            _save_state(st)
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Collapsible Agents Tree panel for Herdr TUI.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("toggle", help="Toggle docked Agents Tree panel.")

    p_view = sub.add_parser("view", help="Run interactive Agents Tree UI.")
    p_view.add_argument("--pane", default=None, help="Pane ID hosting this viewer.")
    p_view.add_argument("--auto-close", action="store_true", help="Exit after clicking an agent (popup mode).")
    p_view.add_argument("--once", action="store_true", help="Render one frame and exit (testing).")

    args = parser.parse_args(argv)
    if args.cmd == "toggle":
        return cmd_toggle()
    return cmd_view(args.pane, args.auto_close, args.once)


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception:
        HERDR_DIR.mkdir(parents=True, exist_ok=True)
        ERROR_LOG.write_text(traceback.format_exc(), encoding="utf-8")
        raise
