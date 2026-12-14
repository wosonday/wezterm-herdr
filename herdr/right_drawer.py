"""Unified right-docked Files (top) + Git Changes (bottom) drawer for Herdr TUI."""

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
from pathlib import Path, PurePosixPath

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
STATE_FILE = HERDR_DIR / ".drawer-state.json"
PYTHON_EXE = sys.executable or "python"
IGNORE_DIRS = {".git", "node_modules", "target", "__pycache__", ".wt", ".venv", "dist", ".pytest_cache"}

ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
SGR_MOUSE_RE = re.compile(r"^\x1b\[<(\d+);(\d+);(\d+)([Mm])")
WSL_UNC_RE = re.compile(
    r"^((?:\\\\\?\\UNC\\|\\\\|//)(?:wsl\.localhost|wsl\$)[\\/]([^\\/]+))(?:[\\/](.*))?$",
    re.IGNORECASE,
)
HUNK_RE = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")

RST = "\x1b[0m"
BOLD = "\x1b[1m"
FG_TEXT = "\x1b[38;2;228;230;235m"
FG_SUB = "\x1b[38;2;152;157;168m"
FG_LINE = "\x1b[38;2;82;86;99m"
FG_BLUE = "\x1b[38;2;138;166;201m"
FG_GREEN = "\x1b[38;2;134;184;154m"
FG_YELLOW = "\x1b[38;2;212;184;124m"
FG_MOD = "\x1b[38;2;249;226;175m"
FG_RED = "\x1b[38;2;217;124;130m"
FG_PURP = "\x1b[38;2;203;166;247m"
FG_PEACH = "\x1b[38;2;250;179;135m"
FG_CYAN = "\x1b[38;2;137;220;235m"
FG_ADD = "\x1b[38;2;166;227;161m"
BG_ADD = "\x1b[48;2;24;52;36m"
FG_ADD_BAR = "\x1b[38;2;116;214;138m"
FG_DEL = "\x1b[38;2;243;139;168m"
BG_DEL = "\x1b[48;2;58;26;36m"
FG_DEL_BAR = "\x1b[38;2;243;112;148m"
FG_HUNK = "\x1b[38;2;137;220;235m"
BG_HUNK = "\x1b[48;2;32;39;48m"
BG_BADGE_M = "\x1b[48;2;56;49;32m"
BG_BADGE_A = "\x1b[48;2;27;52;38m"
BG_BADGE_D = "\x1b[48;2;60;29;38m"
BG_BADGE_R = "\x1b[48;2;30;45;58m"
BG_SEL = "\x1b[48;2;38;40;46m"
BG_TAB = "\x1b[48;2;44;47;54m"
BG_HDR = "\x1b[48;2;28;29;33m"

if os.name == "nt":
    class _COORD(ctypes.Structure):
        _fields_ = [("X", wintypes.SHORT), ("Y", wintypes.SHORT)]

    class _SMALL_RECT(ctypes.Structure):
        _fields_ = [
            ("Left", wintypes.SHORT),
            ("Top", wintypes.SHORT),
            ("Right", wintypes.SHORT),
            ("Bottom", wintypes.SHORT),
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


def _herdr_bin() -> str | None:
    return _detect_herdr_exe()


def _run(args: list[str], cwd: str | None = None, timeout: float = 8.0) -> subprocess.CompletedProcess[str]:
    """Run subprocess safely with stdin isolated, prompts disabled, and timeouts caught."""
    env = os.environ.copy()
    env["GIT_TERMINAL_PROMPT"] = "0"
    env["GCM_INTERACTIVE"] = "never"
    kwargs: dict = {
        "cwd": cwd,
        "stdin": subprocess.DEVNULL,
        "capture_output": True,
        "text": True,
        "encoding": "utf-8",
        "errors": "replace",
        "timeout": timeout,
        "env": env,
    }
    if os.name == "nt":
        kwargs["creationflags"] = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    try:
        return subprocess.run(args, **kwargs)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(args, 124, "", f"Timed out after {timeout:.0f}s")
    except (OSError, UnicodeEncodeError, ValueError) as exc:
        return subprocess.CompletedProcess(args, 127, "", str(exc))


def _parse_wsl_unc(cwd: str) -> tuple[str, str, str] | None:
    """Return (unc_root, distro, linux_path) for WSL UNC paths."""
    cleaned = cwd.rstrip("\\/")
    if not cleaned:
        return None
    m = WSL_UNC_RE.match(cleaned)
    if not m:
        return None
    unc_root = m.group(1)
    distro = m.group(2)
    rest = (m.group(3) or "").replace("\\", "/").lstrip("/")
    return unc_root, distro, f"/{rest}" if rest else "/"


def _linux_to_wsl_unc(unc_root: str, linux_path: str) -> str:
    rel = linux_path.lstrip("/")
    sep = "/" if unc_root.startswith("//") else "\\"
    if sep == "\\":
        rel = rel.replace("/", "\\")
    return f"{unc_root}{sep}{rel}" if rel else unc_root


def _run_git(git_args: list[str], cwd: str, timeout: float = 8.0) -> subprocess.CompletedProcess[str]:
    """Run git natively or via `wsl.exe --exec env ... git` for WSL UNC paths."""
    if os.name == "nt":
        unc = _parse_wsl_unc(cwd)
        if unc:
            _, distro, linux_path = unc
            return _run(
                [
                    "wsl.exe", "-d", distro, "--exec", "env",
                    "GIT_TERMINAL_PROMPT=0", "GCM_INTERACTIVE=never",
                    "git", "--literal-pathspecs", "-C", linux_path, *git_args,
                ],
                timeout=timeout,
            )
    return _run(["git", "--literal-pathspecs", *git_args], cwd=cwd, timeout=timeout)


def _herdr_json(args: list[str]) -> dict:
    hb = _herdr_bin()
    if not hb:
        raise RuntimeError("herdr CLI not found")
    res = _run([hb, *args])
    if res.returncode != 0:
        raise RuntimeError(res.stderr.strip() or f"herdr exited {res.returncode}")
    return json.loads(res.stdout)


def _load_state() -> dict:
    if not STATE_FILE.exists():
        return {}
    try:
        return json.loads(STATE_FILE.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}


def _save_state(state: dict) -> None:
    STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
    STATE_FILE.write_text(json.dumps(state, indent=2), encoding="utf-8")


def _find_pane_layout(snapshot: dict, tab_id: str, pane_id: str) -> tuple[int, int] | None:
    for lay in snapshot.get("layouts", []):
        if lay.get("tab_id") != tab_id:
            continue
        area_w = lay.get("area", {}).get("width", 0)
        for p in lay.get("panes", []):
            if p.get("pane_id") == pane_id:
                return p.get("rect", {}).get("width", 0), area_w
    return None


def _shrink_right_pane(tab_id: str, pane_id: str) -> None:
    hb = _herdr_bin()
    if not hb:
        return
    snap = _herdr_json(["api", "snapshot"]).get("result", {}).get("snapshot", {})
    dims = _find_pane_layout(snap, tab_id, pane_id)
    if not dims:
        return
    rect_w, area_w = dims
    if area_w <= 0 or rect_w <= area_w * 0.42:
        return
    _run([hb, "pane", "resize", "--pane", pane_id, "--direction", "right", "--amount", "0.22"])
    snap2 = _herdr_json(["api", "snapshot"]).get("result", {}).get("snapshot", {})
    dims2 = _find_pane_layout(snap2, tab_id, pane_id)
    if dims2 and dims2[0] >= rect_w:
        _run([hb, "pane", "resize", "--pane", pane_id, "--direction", "left", "--amount", "0.42"])


def cmd_toggle(focus: str) -> int:
    """Toggle the unified right-docked Files + Changes drawer in the focused tab."""
    hb = _herdr_bin()
    if not hb:
        return 1
    snap = _herdr_json(["api", "snapshot"]).get("result", {}).get("snapshot", {})
    focused_tab = snap.get("focused_tab_id")
    focused_pane = snap.get("focused_pane_id")
    if not focused_tab or not focused_pane:
        return 1

    panes = {p["pane_id"]: p for p in snap.get("panes", []) if p.get("tab_id") == focused_tab}
    state = _load_state()
    entry = state.get(focused_tab)

    if entry and entry.get("pane_id") in panes:
        _run([hb, "pane", "close", entry["pane_id"]])
        state.pop(focused_tab, None)
        _save_state(state)
        return 0

    target = panes.get(focused_pane)
    cwd = (target or {}).get("cwd") or os.getcwd()
    safe_cwd = cwd.rstrip("\\") if (len(cwd) > 3 and not cwd.endswith(":\\")) else cwd
    split_res = _herdr_json([
        "pane", "split", focused_pane,
        "--direction", "right", "--ratio", "0.72", "--cwd", safe_cwd, "--focus",
    ])
    new_pane = split_res["result"]["pane"]["pane_id"]
    _shrink_right_pane(focused_tab, new_pane)
    _run([hb, "pane", "rename", new_pane, "Files & Changes"])

    state[focused_tab] = {"pane_id": new_pane, "main_pane_id": focused_pane}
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
        arg_cwd = safe_cwd.replace("\\", "/") if (len(safe_cwd) == 3 and safe_cwd[1:] == ":\\") else safe_cwd
        py_cmd = f'& "{PYTHON_EXE}"' if " " in PYTHON_EXE else PYTHON_EXE
        script_arg = f'"{script_path}"' if " " in script_path else script_path
        viewer_cmd = f'{py_cmd} {script_arg} view --focus {focus} --pane {new_pane} --cwd "{arg_cwd}"'
    else:
        viewer_cmd = (
            f"{shlex.quote(PYTHON_EXE)} {shlex.quote(script_path)} "
            f"view --focus {focus} --pane {new_pane} --cwd {shlex.quote(cwd)}"
        )
    _run([hb, "pane", "run", new_pane, viewer_cmd])
    return 0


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
    sz = shutil.get_terminal_size((46, 36))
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


def _resolve_repo_root(cwd: str) -> str | None:
    """Resolve git repository top-level directory, keeping WSL UNC format when applicable."""
    res = _run_git(["rev-parse", "--show-toplevel"], cwd)
    if res.returncode != 0:
        return None
    top = res.stdout.strip()
    if not top:
        return None
    if os.name == "nt":
        unc = _parse_wsl_unc(cwd)
        if unc:
            return _linux_to_wsl_unc(unc[0], top)
    return top


def _head_state(repo_root: str) -> str:
    """Return 'yes' if HEAD exists, 'unborn' if repo has no commits, or 'error' on failure."""
    res = _run_git(["rev-parse", "--verify", "-q", "HEAD"], repo_root)
    if res.returncode == 0:
        return "yes"
    if res.returncode == 1:
        return "unborn"
    return "error"


def _numstat_map(repo_root: str, cached: bool) -> dict[str, tuple[int, int]]:
    """Parse `git diff --numstat -z` including renames and non-ASCII paths."""
    args = ["-c", "core.quotepath=false", "diff", "--numstat", "-z"]
    if cached:
        args.append("--cached")
    res = _run_git(args, repo_root)
    out: dict[str, tuple[int, int]] = {}
    if res.returncode != 0 or not res.stdout:
        return out

    tokens = res.stdout.split("\0")
    i = 0
    while i < len(tokens):
        tok = tokens[i]
        i += 1
        if not tok:
            continue
        parts = tok.split("\t", 2)
        if len(parts) < 3:
            continue
        a = int(parts[0]) if parts[0].isdigit() else 0
        d = int(parts[1]) if parts[1].isdigit() else 0
        path = parts[2]
        if path == "" and i + 1 < len(tokens):
            # Rename format in -z mode: `a\td\t\0orig\0new\0`
            _orig = tokens[i]
            path = tokens[i + 1]
            i += 2
        if path:
            prev_a, prev_d = out.get(path, (0, 0))
            out[path] = (prev_a + a, prev_d + d)
    return out


def _load_git_state(cwd: str) -> dict:
    """Return structured git branch, ahead/behind, staged, unstaged, and error state."""
    repo_root = _resolve_repo_root(cwd)
    if not repo_root:
        return {"is_repo": False, "error": None, "repo_root": None, "branch": "", "ahead": 0, "behind": 0, "staged": [], "unstaged": []}

    res = _run_git(["-c", "core.quotepath=false", "status", "--porcelain=v2", "--branch", "-z", "-uall"], repo_root)
    if res.returncode != 0:
        err = res.stderr.strip().splitlines()[0] if res.stderr.strip() else f"git status failed ({res.returncode})"
        return {"is_repo": True, "error": err, "repo_root": repo_root, "branch": "", "ahead": 0, "behind": 0, "staged": [], "unstaged": []}

    st_stats = _numstat_map(repo_root, cached=True)
    wt_stats = _numstat_map(repo_root, cached=False)
    branch = ""
    ahead = 0
    behind = 0
    staged: list[dict] = []
    unstaged: list[dict] = []

    tokens = res.stdout.split("\0")
    i = 0
    while i < len(tokens):
        line = tokens[i]
        i += 1
        if not line:
            continue
        if line.startswith("# branch.head "):
            branch = line[len("# branch.head ") :].strip()
        elif line.startswith("# branch.ab "):
            m = re.search(r"\+(\d+)\s+-(\d+)", line)
            if m:
                ahead, behind = int(m.group(1)), int(m.group(2))
        elif line.startswith("1 "):
            parts = line.split(" ", 8)
            if len(parts) == 9:
                xy, path = parts[1], parts[8]
                if xy[0] != ".":
                    add, rem = st_stats.get(path, (0, 0))
                    staged.append({"code": xy[0], "path": path, "add": add, "rem": rem, "staged": True})
                if xy[1] != ".":
                    add, rem = wt_stats.get(path, (0, 0))
                    unstaged.append({"code": xy[1], "path": path, "add": add, "rem": rem, "staged": False})
        elif line.startswith("2 "):
            parts = line.split(" ", 9)
            xy = parts[1] if len(parts) > 1 else ".."
            new_path = parts[9] if len(parts) == 10 else ""
            if i < len(tokens):
                i += 1  # consume origPath NUL token
            if new_path:
                if xy[0] != ".":
                    add, rem = st_stats.get(new_path, (0, 0))
                    staged.append({"code": xy[0], "path": new_path, "add": add, "rem": rem, "staged": True})
                if xy[1] != ".":
                    add, rem = wt_stats.get(new_path, (0, 0))
                    unstaged.append({"code": xy[1], "path": new_path, "add": add, "rem": rem, "staged": False})
        elif line.startswith("u "):
            parts = line.split(" ", 10)
            if len(parts) == 11:
                unstaged.append({"code": "U", "path": parts[10], "add": 0, "rem": 0, "staged": False})
        elif line.startswith("? "):
            unstaged.append({"code": "?", "path": line[2:], "add": 0, "rem": 0, "staged": False})

    return {
        "is_repo": True,
        "error": None,
        "repo_root": repo_root,
        "branch": branch,
        "ahead": ahead,
        "behind": behind,
        "staged": staged,
        "unstaged": unstaged,
    }


def _index_git_tree(gs: dict, tree_root: Path, repo_root: str | None) -> tuple[dict[str, dict], set[str]]:
    """Map tree-relative POSIX paths -> combined {code, add, rem} and dirty ancestor dirs."""
    file_map: dict[str, dict] = {}
    dirty_dirs: set[str] = set()
    if not gs.get("is_repo") or not repo_root:
        return file_map, dirty_dirs

    try:
        prefix = os.path.relpath(str(tree_root), repo_root).replace("\\", "/")
    except ValueError:
        return file_map, dirty_dirs
    if prefix == ".":
        prefix = ""

    for item in [*gs.get("staged", []), *gs.get("unstaged", [])]:
        rel_repo = item["path"]
        if prefix:
            if not rel_repo.startswith(prefix + "/"):
                continue
            rel = rel_repo[len(prefix) + 1 :]
        else:
            rel = rel_repo

        cur = file_map.get(rel)
        if cur is None:
            file_map[rel] = {"code": item["code"], "add": item["add"], "rem": item["rem"]}
        else:
            cur["add"] += item["add"]
            cur["rem"] += item["rem"]
            if not item.get("staged"):
                cur["code"] = item["code"]

        parent = PurePosixPath(rel).parent
        while str(parent) not in ("", "."):
            dirty_dirs.add(str(parent))
            parent = parent.parent
    return file_map, dirty_dirs


def git_stage(repo_root: str, path: str) -> tuple[bool, str]:
    res = _run_git(["add", "--", path], repo_root)
    return (res.returncode == 0, f"Staged {Path(path).name}" if res.returncode == 0 else (res.stderr.strip() or "git add failed"))


def git_unstage(repo_root: str, path: str) -> tuple[bool, str]:
    hs = _head_state(repo_root)
    if hs == "error":
        return False, "Cannot verify HEAD; unstage aborted"
    if hs == "yes":
        res = _run_git(["restore", "--staged", "--", path], repo_root)
    else:
        res = _run_git(["rm", "--cached", "-f", "--", path], repo_root)
    return (res.returncode == 0, f"Unstaged {Path(path).name}" if res.returncode == 0 else (res.stderr.strip() or "unstage failed"))


def git_stage_all(repo_root: str) -> tuple[bool, str]:
    res = _run_git(["add", "-A"], repo_root)
    return (res.returncode == 0, "Staged all changes" if res.returncode == 0 else (res.stderr.strip() or "git add -A failed"))


def git_unstage_all(repo_root: str) -> tuple[bool, str]:
    hs = _head_state(repo_root)
    if hs == "error":
        return False, "Cannot verify HEAD; unstage aborted"
    if hs == "yes":
        res = _run_git(["reset"], repo_root)
    else:
        res = _run_git(["rm", "-r", "--cached", "-f", "--", "."], repo_root)
    return (res.returncode == 0, "Unstaged all changes" if res.returncode == 0 else (res.stderr.strip() or "unstage all failed"))


def git_commit(repo_root: str, message: str) -> tuple[bool, str]:
    msg = message.strip()
    if not msg:
        return False, "Empty commit message"
    res = _run_git(["commit", "-m", msg], repo_root, timeout=15.0)
    if res.returncode != 0:
        err = (res.stderr or res.stdout).strip().splitlines()
        return False, err[0] if err else "git commit failed"
    first = res.stdout.strip().splitlines()[0] if res.stdout.strip() else "Committed"
    return True, first


def git_discard(repo_root: str, item: dict) -> tuple[bool, str]:
    if item.get("code") == "?":
        return False, "Refused: untracked file (not deleted)"
    if item.get("staged"):
        return False, "Unstage file before discarding"
    res = _run_git(["checkout", "--", item["path"]], repo_root)
    return (res.returncode == 0, f"Discarded {Path(item['path']).name}" if res.returncode == 0 else (res.stderr.strip() or "discard failed"))


def git_fetch(repo_root: str) -> tuple[bool, str]:
    res = _run_git(["fetch"], repo_root, timeout=20.0)
    return (res.returncode == 0, "Fetched remote" if res.returncode == 0 else (res.stderr.strip().splitlines()[0] if res.stderr.strip() else "git fetch failed"))


def git_log_lines(repo_root: str) -> list[str]:
    res = _run_git(["log", "--graph", "--oneline", "--decorate", "--color=always", "-n", "30"], repo_root)
    if res.returncode != 0:
        return [f"{FG_RED}{res.stderr.strip() or 'No commit history'}{RST}"]
    lines = [ln.replace("\t", "    ") for ln in res.stdout.splitlines()]
    return lines or [f"{FG_SUB}(no commits yet){RST}"]


def _format_diff_lines(raw_diff: str) -> tuple[list[str], list[int]]:
    """Colorize unified diff in vivid Git green/red and return hunk line indices."""
    lines: list[str] = []
    hunks: list[int] = []
    in_hunk = False
    for raw in raw_diff.splitlines():
        ln = raw.replace("\t", "    ")
        if ln.startswith("@@"):
            in_hunk = True
            hunks.append(len(lines))
            lines.append(f"{BG_HUNK}{FG_HUNK}{BOLD}▎ {ln}{RST}")
        elif not in_hunk and ln.startswith("--- "):
            lines.append(f"{FG_DEL}{ln}{RST}")
        elif not in_hunk and ln.startswith("+++ "):
            lines.append(f"{FG_ADD}{ln}{RST}")
        elif not in_hunk and ln.startswith(("diff ", "index ")):
            lines.append(f"{FG_PURP}{ln}{RST}")
        elif in_hunk and ln.startswith("+"):
            lines.append(f"{BG_ADD}{FG_ADD_BAR}▎{FG_ADD}{ln}{RST}")
        elif in_hunk and ln.startswith("-"):
            lines.append(f"{BG_DEL}{FG_DEL_BAR}▎{FG_DEL}{ln}{RST}")
        else:
            lines.append(f"{FG_LINE}│{FG_TEXT}{ln}{RST}")
    return lines, hunks


def _read_head_bytes(path: Path, limit: int = 65536) -> bytes:
    with path.open("rb") as f:
        return f.read(limit)


def _load_diff_lines(repo_root: str | None, item: dict) -> tuple[list[str], list[int]]:
    path = item["path"]
    if not repo_root:
        return [f"{FG_SUB}(not a git repository){RST}"], []
    if item["code"] == "?":
        p = Path(repo_root) / path
        try:
            if p.is_dir():
                return [f"{FG_SUB}(directory: {path}){RST}"], []
            raw = _read_head_bytes(p)
        except OSError as exc:
            return [f"{FG_RED}Cannot read: {exc}{RST}"], []
        if b"\x00" in raw:
            return [f"{FG_SUB}(binary file){RST}"], []
        content = raw.decode("utf-8", errors="replace").splitlines()
        lines = [f"{BG_ADD}{FG_ADD}+ {ln.replace(chr(9), '    ')}{RST}" for ln in content[:400]]
        return (lines or [f"{FG_SUB}(empty file){RST}"], [0] if lines else [])

    args = ["diff", "--no-color", "--cached", "--", path] if item.get("staged") else ["diff", "--no-color", "--", path]
    res = _run_git(args, repo_root)
    if res.returncode == 0 and res.stdout.strip():
        return _format_diff_lines(res.stdout)
    # Fallback to combined staged+unstaged if item came from merged tree view
    if not item.get("staged"):
        res2 = _run_git(["diff", "--no-color", "--cached", "--", path], repo_root)
        if res2.returncode == 0 and res2.stdout.strip():
            return _format_diff_lines(res2.stdout)
    return [f"{FG_SUB}(no diff output){RST}"], []


def _parse_unified_zero_hunks(raw_diff: str) -> tuple[dict[int, list[str]], set[int], list[str]]:
    """Parse `git diff --unified=0` into (deleted_before_new_line, added_new_lines, trailing_deletes)."""
    deletes_before: dict[int, list[str]] = {}
    added_lines: set[int] = set()
    trailing_deletes: list[str] = []

    cur_new = 0
    pending_dels: list[str] = []
    pending_new_start = 1
    in_hunk = False

    def flush_pending() -> None:
        nonlocal pending_dels
        if pending_dels:
            if pending_new_start <= 0:
                deletes_before.setdefault(1, []).extend(pending_dels)
            else:
                deletes_before.setdefault(pending_new_start, []).extend(pending_dels)
            pending_dels = []

    for raw in raw_diff.splitlines():
        m = HUNK_RE.match(raw)
        if m:
            flush_pending()
            new_start = int(m.group(3))
            new_count = int(m.group(4)) if m.group(4) is not None else 1
            pending_new_start = (new_start + 1) if new_count == 0 else max(1, new_start)
            cur_new = max(1, new_start)
            in_hunk = True
            continue
        if not in_hunk:
            continue
        if raw.startswith("-"):
            pending_dels.append(raw[1:].replace("\t", "    "))
        elif raw.startswith("+"):
            flush_pending()
            added_lines.add(cur_new)
            cur_new += 1
        elif raw.startswith("\\"):
            continue
    flush_pending()
    return deletes_before, added_lines, trailing_deletes


def _load_file_with_git_gutter(
    repo_root: str | None, rel_repo_path: str | None, abs_path: Path, is_untracked: bool = False,
) -> tuple[list[str], list[int]]:
    """Render file contents with inline green additions and red deletions."""
    try:
        raw = _read_head_bytes(abs_path)
    except OSError as exc:
        return [f"{FG_RED}Cannot read: {exc}{RST}"], []
    if b"\x00" in raw:
        try:
            sz = abs_path.stat().st_size
            return [f"{FG_SUB}(binary file, {sz} bytes){RST}"], []
        except OSError:
            return [f"{FG_SUB}(binary file){RST}"], []

    text_lines = raw.decode("utf-8", errors="replace").splitlines()
    if is_untracked:
        out = [f"{BG_ADD}{FG_ADD_BAR}▎{FG_ADD}+ {i + 1:>3} │ {ln.replace(chr(9), '    ')}{RST}" for i, ln in enumerate(text_lines[:500])]
        return (out or [f"{FG_SUB}(empty file){RST}"], [0] if out else [])

    deletes_before: dict[int, list[str]] = {}
    added_lines: set[int] = set()
    if repo_root and rel_repo_path:
        res = _run_git(["diff", "--no-color", "--unified=0", "--", rel_repo_path], repo_root)
        if res.returncode == 0 and not res.stdout.strip():
            res = _run_git(["diff", "--no-color", "--unified=0", "--cached", "--", rel_repo_path], repo_root)
        if res.returncode == 0 and res.stdout.strip():
            deletes_before, added_lines, _ = _parse_unified_zero_hunks(res.stdout)

    out: list[str] = []
    hunks: list[int] = []
    in_change_block = False

    for idx, raw_ln in enumerate(text_lines[:500], 1):
        ln = raw_ln.replace("\t", "    ")
        if idx in deletes_before:
            if not in_change_block:
                hunks.append(len(out))
                in_change_block = True
            for d_ln in deletes_before[idx]:
                out.append(f"{BG_DEL}{FG_DEL_BAR}▎{FG_DEL}-    │ {d_ln}{RST}")

        if idx in added_lines:
            if not in_change_block:
                hunks.append(len(out))
                in_change_block = True
            out.append(f"{BG_ADD}{FG_ADD_BAR}▎{FG_ADD}+ {idx:>2} │ {ln}{RST}")
        else:
            in_change_block = False
            out.append(f"{FG_SUB}  {idx:>2} {FG_LINE}│ {FG_TEXT}{ln}{RST}")

    # Any deletions past the last shown line
    max_shown = len(text_lines[:500])
    for d_idx in sorted(k for k in deletes_before if k > max_shown):
        if not in_change_block:
            hunks.append(len(out))
            in_change_block = True
        for d_ln in deletes_before[d_idx]:
            out.append(f"{BG_DEL}{FG_DEL_BAR}▎{FG_DEL}-    │ {d_ln}{RST}")

    return (out or [f"{FG_SUB}(empty file){RST}"], hunks)


def _build_tree(root: Path, expanded: set[Path], depth: int = 0) -> list[dict]:
    entries: list[dict] = []
    try:
        children = sorted(root.iterdir(), key=lambda p: (not p.is_dir(), p.name.lower()))
    except OSError:
        return entries

    for child in children:
        if child.name in IGNORE_DIRS:
            continue
        is_dir = child.is_dir()
        try:
            rel_posix = child.relative_to(root if depth == 0 else root).as_posix()
        except ValueError:
            rel_posix = child.name
        entries.append({"path": child, "name": child.name, "rel": rel_posix, "is_dir": is_dir, "depth": depth})
        if is_dir and child in expanded:
            entries.extend(_build_tree_inner(root, child, expanded, depth + 1))
    return entries


def _build_tree_inner(tree_root: Path, folder: Path, expanded: set[Path], depth: int) -> list[dict]:
    entries: list[dict] = []
    try:
        children = sorted(folder.iterdir(), key=lambda p: (not p.is_dir(), p.name.lower()))
    except OSError:
        return entries
    for child in children:
        if child.name in IGNORE_DIRS:
            continue
        is_dir = child.is_dir()
        rel_posix = child.relative_to(tree_root).as_posix()
        entries.append({"path": child, "name": child.name, "rel": rel_posix, "is_dir": is_dir, "depth": depth})
        if is_dir and child in expanded:
            entries.extend(_build_tree_inner(tree_root, child, expanded, depth + 1))
    return entries


def _split_geometry(height: int) -> tuple[int, int, int]:
    avail = max(0, height - 5)
    files_h = max(0, int(avail * 0.56))
    changes_hdr_row = 2 + files_h
    changes_h = max(0, height - 1 - (changes_hdr_row + 2))
    return files_h, changes_hdr_row, changes_h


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
        self._active = False

    def __enter__(self) -> "_WinConsoleInput":
        if hasattr(sys.stdout, "reconfigure"):
            sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        if self._k32.GetConsoleMode(self._h_out, ctypes.byref(self._orig_out)):
            self._k32.SetConsoleMode(self._h_out, self._orig_out.value | 0x0004)
        if self._k32.GetConsoleMode(self._h_in, ctypes.byref(self._orig_in)):
            new_mode = (self._orig_in.value & ~0x0047) | 0x0298
            self._k32.SetConsoleMode(self._h_in, new_mode)
            self._active = True
        sys.stdout.write("\x1b[?1049h\x1b[?25l\x1b[?1000h\x1b[?1006h")
        sys.stdout.flush()
        return self

    def __exit__(self, *_: object) -> None:
        try:
            sys.stdout.write("\x1b[?1006l\x1b[?1000l\x1b[?25h\x1b[?1049l")
            sys.stdout.flush()
        finally:
            if self._active:
                self._k32.SetConsoleMode(self._h_in, self._orig_in.value)

    def poll_events(self, timeout_s: float) -> list[tuple]:
        deadline = time.monotonic() + timeout_s
        out: list[tuple] = []
        count = wintypes.DWORD()
        rec = _INPUT_RECORD()
        vk_map = {0x26: "UP", 0x28: "DOWN", 0x25: "LEFT", 0x27: "RIGHT", 0x21: "PGUP", 0x22: "PGDN", 0x1B: "\x1b", 0x0D: "\r", 0x09: "\t", 0x08: "\x08"}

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
    """POSIX / WSL terminal raw input with incremental UTF-8 decoder and EOF guard."""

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
        raw = os.read(self._fd, 128)
        if not raw:
            return [("KEY", "q")]
        self._vt_buf += self._decoder.decode(raw)
        parsed, self._vt_buf = _parse_vt_events(self._vt_buf)
        if not parsed and self._vt_buf.startswith("\x1b"):
            more, _, _ = select.select([self._fd], [], [], 0.03)
            if more:
                raw2 = os.read(self._fd, 128)
                if not raw2:
                    return [("KEY", "q")]
                self._vt_buf += self._decoder.decode(raw2)
                parsed, self._vt_buf = _parse_vt_events(self._vt_buf)
            elif self._vt_buf == "\x1b":
                self._vt_buf = ""
                return [("KEY", "\x1b")]
            else:
                self._vt_buf = ""
        return parsed


def _clear_state_pane(pane_id: str | None) -> None:
    if not pane_id:
        return
    state = _load_state()
    changed = False
    for tab_id, entry in list(state.items()):
        if entry.get("pane_id") == pane_id:
            state.pop(tab_id, None)
            changed = True
    if changed:
        _save_state(state)


def _build_change_rows(gs: dict) -> tuple[list[dict], list[int]]:
    rows: list[dict] = []
    selectable: list[int] = []
    if not gs["is_repo"]:
        rows.append({"kind": "info", "text": f"{FG_SUB}Not a git repository.{RST}"})
        return rows, selectable
    if gs.get("error"):
        rows.append({"kind": "info", "text": f"{FG_DEL}Git error: {gs['error']}{RST}"})
        return rows, selectable

    staged = gs["staged"]
    unstaged = gs["unstaged"]
    if not staged and not unstaged:
        rows.append({"kind": "info", "text": f"{FG_ADD}{BOLD}✓ Working tree clean{RST}"})
        return rows, selectable

    if staged:
        rows.append({"kind": "section", "title": f"● Staged ({len(staged)})", "color": FG_ADD})
        for item in staged:
            selectable.append(len(rows))
            rows.append({"kind": "item", "item": item})
    if unstaged:
        rows.append({"kind": "section", "title": f"● Changes ({len(unstaged)})", "color": FG_MOD})
        for item in unstaged:
            selectable.append(len(rows))
            rows.append({"kind": "item", "item": item})
    return rows, selectable


def _rel_to_repo(abs_path: Path, repo_root: str | None) -> str | None:
    if not repo_root:
        return None
    try:
        return os.path.relpath(str(abs_path), repo_root).replace("\\", "/")
    except ValueError:
        return None


def cmd_view(focus: str, pane_id: str | None, cwd: str, once: bool) -> int:
    root = Path(cwd) if (os.name == "nt" and _parse_wsl_unc(cwd)) else Path(cwd).resolve()
    active_panel = focus
    expanded: set[Path] = set()
    sel = {"files": 0, "changes": 0}
    scroll = {"files": 0, "changes": 0}
    follow_sel = {"files": True, "changes": True}

    preview_mode: str | None = None  # None | "file" | "diff" | "log"
    preview_title = ""
    preview_lines: list[str] | None = None
    preview_hunks: list[int] = []
    preview_scroll = 0
    preview_ctx: dict = {}

    last_refresh = 0.0
    git_state: dict = {"is_repo": False, "error": None, "repo_root": None, "branch": "", "ahead": 0, "behind": 0, "staged": [], "unstaged": []}
    git_file_map: dict[str, dict] = {}
    git_dirty_dirs: set[str] = set()
    change_rows: list[dict] = []
    change_sel_rows: list[int] = []
    tree_cache: list[dict] = []

    input_mode: str | None = None  # None | "commit" | "discard"
    commit_buf = ""
    discard_target: dict | None = None
    flash_msg = ""
    flash_ok = True
    flash_until = 0.0

    def set_flash(ok: bool, msg: str) -> None:
        nonlocal flash_msg, flash_ok, flash_until
        flash_ok, flash_msg, flash_until = ok, msg, time.monotonic() + 3.0

    def refresh_data() -> None:
        nonlocal git_state, git_file_map, git_dirty_dirs, change_rows, change_sel_rows, tree_cache, last_refresh
        new_gs = _load_git_state(str(root))
        if new_gs.get("error"):
            if git_state.get("is_repo") and git_state.get("repo_root") == new_gs.get("repo_root"):
                git_state["error"] = new_gs["error"]
            else:
                git_state = new_gs
            set_flash(False, new_gs["error"])
        else:
            git_state = new_gs
        git_file_map, git_dirty_dirs = _index_git_tree(git_state, root, git_state.get("repo_root"))
        change_rows, change_sel_rows = _build_change_rows(git_state)
        tree_cache = _build_tree(root, expanded)
        last_refresh = time.monotonic()

    def clamp_files(view_h: int) -> None:
        total = len(tree_cache)
        if total <= 0:
            sel["files"] = scroll["files"] = 0
            return
        sel["files"] = max(0, min(sel["files"], total - 1))
        if follow_sel["files"]:
            if sel["files"] < scroll["files"]:
                scroll["files"] = sel["files"]
            elif sel["files"] >= scroll["files"] + view_h:
                scroll["files"] = sel["files"] - view_h + 1
        scroll["files"] = max(0, min(scroll["files"], max(0, total - view_h)))

    def clamp_changes(view_h: int) -> None:
        if not change_sel_rows:
            sel["changes"] = 0
            scroll["changes"] = max(0, min(scroll["changes"], max(0, len(change_rows) - view_h)))
            return
        sel["changes"] = max(0, min(sel["changes"], len(change_sel_rows) - 1))
        if follow_sel["changes"]:
            cur_row = change_sel_rows[sel["changes"]]
            if cur_row < scroll["changes"]:
                scroll["changes"] = cur_row
            elif cur_row >= scroll["changes"] + view_h:
                scroll["changes"] = cur_row - view_h + 1
        scroll["changes"] = max(0, min(scroll["changes"], max(0, len(change_rows) - view_h)))

    def selected_change_item() -> dict | None:
        if not change_sel_rows:
            return None
        row_idx = change_sel_rows[max(0, min(sel["changes"], len(change_sel_rows) - 1))]
        return change_rows[row_idx].get("item")

    def toggle_item_stage(item: dict) -> None:
        repo_root = git_state.get("repo_root")
        if not repo_root:
            return
        ok, msg = git_unstage(repo_root, item["path"]) if item.get("staged") else git_stage(repo_root, item["path"])
        set_flash(ok, msg)
        refresh_data()

    def load_preview() -> None:
        nonlocal preview_lines, preview_hunks, preview_scroll, preview_title
        repo_root = git_state.get("repo_root")
        if preview_mode == "file":
            abs_p = preview_ctx["abs_path"]
            rel_repo = preview_ctx.get("rel_repo")
            is_untracked = preview_ctx.get("untracked", False)
            preview_title = abs_p.name
            preview_lines, preview_hunks = _load_file_with_git_gutter(repo_root, rel_repo, abs_p, is_untracked)
        elif preview_mode == "diff":
            item = preview_ctx["item"]
            preview_title = f"{'[staged] ' if item.get('staged') else ''}{item['path']}"
            preview_lines, preview_hunks = _load_diff_lines(repo_root, item)
        elif preview_mode == "log":
            preview_title = f"git log ({git_state['branch'] or 'HEAD'})"
            preview_lines = git_log_lines(repo_root) if repo_root else [f"{FG_SUB}(not a git repo){RST}"]
            preview_hunks = []
        view_h = max(1, _term_size()[1] - 3)
        max_sc = max(0, len(preview_lines or []) - view_h)
        preview_scroll = min(max_sc, preview_hunks[0]) if preview_hunks else 0

    def open_file_node(idx: int) -> None:
        nonlocal preview_mode, preview_ctx
        if not (0 <= idx < len(tree_cache)):
            return
        sel["files"] = idx
        follow_sel["files"] = True
        node = tree_cache[idx]
        if node["is_dir"]:
            if node["path"] in expanded:
                expanded.remove(node["path"])
            else:
                expanded.add(node["path"])
            refresh_data()
            return
        g_info = git_file_map.get(node["rel"])
        rel_repo = _rel_to_repo(node["path"], git_state.get("repo_root"))
        preview_mode = "diff" if g_info else "file"
        preview_ctx = {
            "abs_path": node["path"],
            "rel_repo": rel_repo,
            "untracked": bool(g_info and g_info["code"] == "?"),
            "item": {"code": g_info["code"], "path": rel_repo or node["rel"], "staged": False} if g_info else None,
        }
        load_preview()

    def open_change_preview(item: dict) -> None:
        nonlocal preview_mode, preview_ctx
        repo_root = git_state.get("repo_root")
        abs_p = Path(repo_root) / item["path"] if repo_root else root / item["path"]
        preview_mode = "diff"
        preview_ctx = {
            "abs_path": abs_p,
            "rel_repo": item["path"],
            "untracked": item.get("code") == "?",
            "item": item,
        }
        load_preview()

    def toggle_preview_mode() -> None:
        nonlocal preview_mode
        if preview_mode == "file" and preview_ctx.get("item") is not None:
            preview_mode = "diff"
            load_preview()
        elif preview_mode == "diff" and preview_ctx.get("abs_path") and preview_ctx["abs_path"].exists():
            preview_mode = "file"
            load_preview()

    def jump_hunk(direction: int) -> None:
        nonlocal preview_scroll
        if not preview_hunks:
            return
        view_h = max(1, _term_size()[1] - 3)
        max_sc = max(0, len(preview_lines or []) - view_h)
        if direction > 0:
            nxt = [h for h in preview_hunks if h > preview_scroll]
            target = nxt[0] if nxt else preview_hunks[0]
        else:
            prv = [h for h in preview_hunks if h < preview_scroll]
            target = prv[-1] if prv else preview_hunks[-1]
        preview_scroll = max(0, min(max_sc, target))

    def render(width: int, height: int) -> str:
        rule = f"{FG_LINE}{'─' * width}{RST}"
        close_btn = f"{FG_RED}{BOLD}[x]{RST}"

        if preview_lines is not None:
            view_h = max(1, height - 3)
            back_btn = f"{BG_TAB}{BOLD}{FG_TEXT} <- Back {RST}"
            can_switch = (
                (preview_mode == "file" and preview_ctx.get("item") is not None)
                or (preview_mode == "diff" and preview_ctx.get("abs_path") and preview_ctx["abs_path"].exists())
            )
            mode_btn = f"{BG_TAB}{FG_HUNK}[Diff]{RST} " if preview_mode == "file" and can_switch else (
                f"{BG_TAB}{FG_HUNK}[File]{RST} " if preview_mode == "diff" and can_switch else ""
            )
            mode_vis = 7 if mode_btn else 0
            title_w = max(0, width - 15 - mode_vis)
            hdr = f"{back_btn} {mode_btn}{FG_TEXT}{BOLD}{_clip(preview_title, title_w):<{title_w}} {close_btn}"
            max_sc = max(0, len(preview_lines) - view_h)
            sc = max(0, min(preview_scroll, max_sc))
            sliced = preview_lines[sc : sc + view_h]
            padded = sliced + [""] * max(0, view_h - len(sliced))
            rows = ["\x1b[H", _clip_ansi(hdr, width) + "\x1b[K", rule + "\x1b[K"]
            rows.extend(_clip_ansi(ln, width) + "\x1b[K" for ln in padded)
            mode_hint = "d:file" if preview_mode == "diff" else ("d:diff" if preview_ctx.get("item") else "")
            if preview_hunks:
                p_foot = f"↑↓:scroll n/N:hunk({len(preview_hunks)}) {mode_hint} Esc:back".replace("  ", " ")
            else:
                p_foot = "Wheel/↑↓:scroll Esc:back q:close"
            rows.append(_clip_ansi(f"{FG_SUB}{p_foot}{RST}", width) + "\x1b[K")
            return "\r\n".join(rows)

        files_h, _, changes_h = _split_geometry(height)
        f_bg = BG_TAB if active_panel == "files" else BG_HDR
        c_bg = BG_TAB if active_panel == "changes" else BG_HDR
        f_fg = FG_TEXT if active_panel == "files" else FG_SUB
        c_fg = FG_TEXT if active_panel == "changes" else FG_SUB

        proj = root.name or str(root)
        f_proj = _clip(proj, max(0, width - 13))
        f_pad = " " * max(0, width - 12 - len(f_proj))
        f_hdr = f"{f_bg}{BOLD}{f_fg} FILES {RST}{f_bg} {FG_SUB}{f_proj}{f_pad}{RST}{close_btn}"

        clamp_files(files_h)
        f_rows: list[str] = []
        if not tree_cache:
            f_rows.append(f"{FG_SUB}(empty directory){RST}")
        else:
            for i in range(scroll["files"], min(len(tree_cache), scroll["files"] + files_h)):
                node = tree_cache[i]
                indent = "  " * node["depth"]
                row_bg = BG_SEL if (active_panel == "files" and i == sel["files"]) else ""
                if node["is_dir"]:
                    marker = "▾ " if node["path"] in expanded else "▸ "
                    dirty = node["rel"] in git_dirty_dirs
                    dot = f" {FG_YELLOW}•{RST}" if dirty else ""
                    name_max = max(3, width - len(indent) - 2 - (2 if dirty else 0))
                    f_rows.append(f"{row_bg}{indent}{FG_BLUE}{marker}{_clip(node['name'], name_max)}{dot}{RST}")
                else:
                    g = git_file_map.get(node["rel"])
                    if g:
                        t_col = {"M": FG_YELLOW, "A": FG_ADD, "?": FG_ADD, "D": FG_DEL, "R": FG_BLUE, "U": FG_DEL}.get(g["code"], FG_TEXT)
                        add_s = f"+{g['add']}" if g["add"] else ""
                        del_s = f"-{g['rem']}" if g["rem"] else ""
                        parts_s = [p for p in (add_s, del_s) if p]
                        stat_vis = (" " + " ".join(parts_s)) if parts_s else ""
                        badge_vis = f" {g['code']}"
                        name_w = max(4, width - len(indent) - 2 - len(stat_vis) - len(badge_vis) - 1)
                        stat_colored = ""
                        if add_s:
                            stat_colored += f" {FG_ADD}{add_s}{RST}{row_bg}"
                        if del_s:
                            stat_colored += f" {FG_DEL}{del_s}{RST}{row_bg}"
                        f_rows.append(
                            f"{row_bg}{indent}  {t_col}{_clip(node['name'], name_w):<{name_w}}{RST}{row_bg}"
                            f"{stat_colored} {t_col}{BOLD}{g['code']}{RST}"
                        )
                    else:
                        f_rows.append(f"{row_bg}{indent}  {FG_TEXT}{_clip(node['name'], max(3, width - len(indent) - 3))}{RST}")
        f_rows.extend([""] * max(0, files_h - len(f_rows)))

        sum_add = sum(it["add"] for it in git_state["staged"] + git_state["unstaged"])
        sum_rem = sum(it["rem"] for it in git_state["staged"] + git_state["unstaged"])
        br_name = git_state["branch"]
        tot_vis = (f" +{sum_add}" if sum_add else "") + (f" -{sum_rem}" if sum_rem else "")
        ab_vis = (f" ↑{git_state['ahead']}" if git_state["ahead"] else "") + (f" ↓{git_state['behind']}" if git_state["behind"] else "")
        br_max = max(0, width - 12 - len(tot_vis) - len(ab_vis))
        br_seg = f"{FG_PURP}{BOLD} {_clip(br_name, br_max)}{RST}{c_bg}" if br_name and br_max >= 3 else ""
        ab_seg = ""
        if git_state["ahead"]:
            ab_seg += f"{FG_CYAN} ↑{git_state['ahead']}{RST}{c_bg}"
        if git_state["behind"]:
            ab_seg += f"{FG_PEACH} ↓{git_state['behind']}{RST}{c_bg}"
        tot_seg = ""
        if sum_add:
            tot_seg += f"{FG_ADD} +{sum_add}{RST}{c_bg}"
        if sum_rem:
            tot_seg += f"{FG_DEL} -{sum_rem}{RST}{c_bg}"
        c_hdr = f"{c_bg}{BOLD}{c_fg} CHANGES {RST}{c_bg} {br_seg}{ab_seg}{tot_seg}{RST}"

        clamp_changes(changes_h)
        active_row = change_sel_rows[sel["changes"]] if change_sel_rows else -1
        badge_styles = {
            "M": (FG_MOD, BG_BADGE_M),
            "A": (FG_ADD, BG_BADGE_A),
            "?": (FG_ADD, BG_BADGE_A),
            "D": (FG_DEL, BG_BADGE_D),
            "R": (FG_CYAN, BG_BADGE_R),
            "U": (FG_DEL, BG_BADGE_D),
        }
        c_rows: list[str] = []
        for r_idx in range(scroll["changes"], min(len(change_rows), scroll["changes"] + changes_h)):
            entry = change_rows[r_idx]
            if entry["kind"] == "info":
                c_rows.append(entry["text"])
            elif entry["kind"] == "section":
                c_rows.append(f"{entry['color']}{BOLD}{entry['title']}{RST}")
            else:
                it = entry["item"]
                b_fg, b_bg = badge_styles.get(it["code"], (FG_TEXT, BG_TAB))
                act_btn = f"{FG_DEL}{BOLD}[-]{RST}" if it["staged"] else f"{FG_ADD}{BOLD}[+]{RST}"
                add_s = f"+{it['add']}" if it["add"] else ""
                del_s = f"-{it['rem']}" if it["rem"] else ""
                stat_parts = [p for p in (add_s, del_s) if p]
                stat_vis = (" " + " ".join(stat_parts)) if stat_parts else ""
                if width - 8 - len(stat_vis) < 6:
                    stat_vis = ""
                    add_s = del_s = ""
                name_w = max(3, width - 8 - len(stat_vis))
                row_bg = BG_SEL if (active_panel == "changes" and r_idx == active_row) else ""
                disp_path = _clip(it["path"], name_w)
                pad_spaces = " " * max(0, name_w - len(disp_path))
                if "/" in disp_path:
                    parent, base = disp_path.rsplit("/", 1)
                    path_seg = f"{FG_SUB}{parent}/{FG_TEXT}{BOLD}{base}{RST}{row_bg}{pad_spaces}"
                else:
                    path_seg = f"{FG_TEXT}{BOLD}{disp_path}{RST}{row_bg}{pad_spaces}"
                stat_col = ""
                if add_s:
                    stat_col += f" {FG_ADD}{add_s}{RST}{row_bg}"
                if del_s:
                    stat_col += f" {FG_DEL}{del_s}{RST}{row_bg}"
                c_rows.append(
                    f"{b_bg}{b_fg}{BOLD} {it['code']} {RST}{row_bg} "
                    f"{path_seg}"
                    f"{stat_col} {act_btn}"
                )
        c_rows.extend([""] * max(0, changes_h - len(c_rows)))

        if input_mode == "commit":
            footer = f"{FG_YELLOW}Commit: {FG_TEXT}{_clip(commit_buf, max(1, width - 10))}_"
        elif input_mode == "discard" and discard_target is not None:
            footer = f"{FG_DEL}Discard {_clip(Path(discard_target['path']).name, max(4, width - 16))}? (y/N)"
        elif flash_msg and time.monotonic() < flash_until:
            fcol = FG_ADD if flash_ok else FG_DEL
            footer = f"{fcol}{_clip(flash_msg, width)}"
        elif active_panel == "changes":
            footer = f"{FG_SUB}s:stage c:commit u:undo g:log q:close"
        else:
            footer = f"{FG_SUB}Click:open Tab:panel f:fetch q:close"

        out = ["\x1b[H", _clip_ansi(f_hdr, width) + "\x1b[K", rule + "\x1b[K"]
        out.extend(_clip_ansi(ln, width) + "\x1b[K" for ln in f_rows[:files_h])
        out.append(_clip_ansi(c_hdr, width) + "\x1b[K")
        out.append(rule + "\x1b[K")
        out.extend(_clip_ansi(ln, width) + "\x1b[K" for ln in c_rows[:changes_h])
        out.append(_clip_ansi(footer, width) + "\x1b[K")
        return "\r\n".join(out)

    refresh_data()
    if once:
        w, h = _term_size()
        sys.stdout.write(render(w, h) + "\n")
        return 0

    con_cls = _WinConsoleInput if os.name == "nt" else _PosixConsoleInput
    try:
        with con_cls() as con:
            running = True
            while running:
                if time.monotonic() - last_refresh >= 2.0 and preview_lines is None and input_mode is None:
                    refresh_data()
                w, h = _term_size()
                sys.stdout.write(render(w, h))
                sys.stdout.flush()

                for ev in con.poll_events(0.5):
                    etype = ev[0]
                    files_h, changes_hdr_row, changes_h = _split_geometry(h)

                    if input_mode == "commit":
                        if etype == "KEY":
                            k = ev[1]
                            if k == "\x1b":
                                input_mode = None
                                commit_buf = ""
                            elif k in ("\r", "\n"):
                                repo_root = git_state.get("repo_root")
                                ok, msg = git_commit(repo_root, commit_buf) if repo_root else (False, "Not a git repo")
                                set_flash(ok, msg)
                                input_mode = None
                                commit_buf = ""
                                refresh_data()
                            elif k in ("\x08", "\x7f"):
                                commit_buf = commit_buf[:-1]
                            elif len(k) == 1 and ord(k) >= 32 and not (0xD800 <= ord(k) <= 0xDFFF):
                                commit_buf += k
                        continue

                    if input_mode == "discard":
                        if etype == "KEY":
                            k = ev[1]
                            repo_root = git_state.get("repo_root")
                            if k in ("y", "Y") and discard_target is not None and repo_root:
                                refresh_data()
                                live_it = next((it for it in git_state["unstaged"] if it["path"] == discard_target["path"]), None)
                                if live_it is None:
                                    set_flash(False, "File status changed; discard aborted")
                                else:
                                    ok, msg = git_discard(repo_root, live_it)
                                    set_flash(ok, msg)
                                refresh_data()
                            else:
                                set_flash(True, "Discard cancelled")
                            input_mode = None
                            discard_target = None
                        continue

                    if etype == "CLICK":
                        col, row = ev[1], ev[2]
                        if row == 0 and col >= w - 4:
                            running = False
                            break
                        if preview_lines is not None:
                            if row == 0 and col < 10:
                                preview_mode = None
                                preview_lines = None
                                preview_hunks = []
                                preview_scroll = 0
                            elif row == 0 and 10 <= col <= 18:
                                toggle_preview_mode()
                            continue
                        if row == 0:
                            active_panel = "files"
                        elif 2 <= row < 2 + files_h:
                            active_panel = "files"
                            open_file_node(scroll["files"] + (row - 2))
                        elif row == changes_hdr_row:
                            active_panel = "changes"
                        elif changes_hdr_row + 2 <= row < h - 1:
                            active_panel = "changes"
                            follow_sel["changes"] = True
                            r_idx = scroll["changes"] + (row - (changes_hdr_row + 2))
                            if 0 <= r_idx < len(change_rows) and change_rows[r_idx]["kind"] == "item":
                                sel["changes"] = change_sel_rows.index(r_idx)
                                item = change_rows[r_idx]["item"]
                                if col >= w - 4:
                                    toggle_item_stage(item)
                                else:
                                    open_change_preview(item)

                    elif etype in ("WHEEL_UP", "WHEEL_DOWN"):
                        step = -3 if etype == "WHEEL_UP" else 3
                        row = ev[2]
                        if preview_lines is not None:
                            max_sc = max(0, len(preview_lines) - max(1, h - 3))
                            preview_scroll = max(0, min(max_sc, preview_scroll + step))
                        elif row < changes_hdr_row:
                            active_panel = "files"
                            follow_sel["files"] = False
                            scroll["files"] = max(0, min(max(0, len(tree_cache) - files_h), scroll["files"] + step))
                        else:
                            active_panel = "changes"
                            follow_sel["changes"] = False
                            scroll["changes"] = max(0, min(max(0, len(change_rows) - changes_h), scroll["changes"] + step))

                    elif etype == "KEY":
                        key = ev[1]
                        if key in ("q", "\x03"):
                            running = False
                            break
                        if key == "r":
                            refresh_data()
                            if preview_lines is not None:
                                load_preview()
                            set_flash(True, "Refreshed")
                            continue
                        if preview_lines is not None:
                            vh = max(1, h - 3)
                            max_sc = max(0, len(preview_lines) - vh)
                            if key in ("\x1b", "b", "LEFT", "h"):
                                preview_mode = None
                                preview_lines = None
                                preview_hunks = []
                                preview_scroll = 0
                            elif key in ("UP", "k"):
                                preview_scroll = max(0, preview_scroll - 1)
                            elif key in ("DOWN", "j"):
                                preview_scroll = min(max_sc, preview_scroll + 1)
                            elif key == "PGUP":
                                preview_scroll = max(0, preview_scroll - vh)
                            elif key == "PGDN":
                                preview_scroll = min(max_sc, preview_scroll + vh)
                            elif key == "n":
                                jump_hunk(1)
                            elif key == "N":
                                jump_hunk(-1)
                            elif key == "d":
                                toggle_preview_mode()
                            continue

                        if key == "\t":
                            active_panel = "changes" if active_panel == "files" else "files"
                        elif key in ("UP", "k"):
                            follow_sel[active_panel] = True
                            sel[active_panel] = max(0, sel[active_panel] - 1)
                        elif key in ("DOWN", "j"):
                            follow_sel[active_panel] = True
                            total = len(tree_cache) if active_panel == "files" else len(change_sel_rows)
                            if total > 0:
                                sel[active_panel] = min(total - 1, sel[active_panel] + 1)
                        elif key in ("\r", "\n", "RIGHT", "l"):
                            if active_panel == "files":
                                open_file_node(sel["files"])
                            else:
                                item = selected_change_item()
                                if item:
                                    open_change_preview(item)
                        elif key in ("LEFT", "h") and active_panel == "files" and tree_cache:
                            follow_sel["files"] = True
                            node = tree_cache[sel["files"]]
                            if node["is_dir"] and node["path"] in expanded:
                                expanded.remove(node["path"])
                            elif node["path"].parent in expanded:
                                expanded.remove(node["path"].parent)
                            refresh_data()
                        elif key == "s" and active_panel == "changes":
                            item = selected_change_item()
                            if item:
                                toggle_item_stage(item)
                        elif key == "S" and active_panel == "changes" and git_state.get("repo_root"):
                            if git_state.get("error"):
                                set_flash(False, "Git status error; staging disabled")
                            elif git_state["unstaged"]:
                                ok, msg = git_stage_all(git_state["repo_root"])
                                set_flash(ok, msg)
                                refresh_data()
                            elif git_state["staged"]:
                                ok, msg = git_unstage_all(git_state["repo_root"])
                                set_flash(ok, msg)
                                refresh_data()
                        elif key == "c":
                            if not git_state["staged"]:
                                set_flash(False, "No staged changes to commit")
                            else:
                                input_mode = "commit"
                                commit_buf = ""
                        elif key == "u" and active_panel == "changes":
                            item = selected_change_item()
                            if item:
                                if item.get("code") == "?":
                                    set_flash(False, "Untracked file not deleted")
                                elif item.get("staged"):
                                    set_flash(False, "Unstage before discarding")
                                else:
                                    input_mode = "discard"
                                    discard_target = item
                        elif key == "f" and git_state.get("repo_root"):
                            ok, msg = git_fetch(git_state["repo_root"])
                            set_flash(ok, msg)
                            refresh_data()
                        elif key == "g":
                            preview_mode = "log"
                            preview_ctx = {}
                            load_preview()
    finally:
        _clear_state_pane(pane_id)

    hb = _herdr_bin()
    if pane_id and hb:
        _run([hb, "pane", "close", pane_id])
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Herdr unified right drawer (Files + Git Changes)")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_toggle = sub.add_parser("toggle")
    p_toggle.add_argument("focus", nargs="?", choices=["files", "changes"], default="files")

    p_view = sub.add_parser("view")
    p_view.add_argument("--focus", choices=["files", "changes"], default="files")
    p_view.add_argument("--pane", default=None)
    p_view.add_argument("--cwd", default=os.getcwd())
    p_view.add_argument("--once", action="store_true")

    args = parser.parse_args()
    if args.cmd == "toggle":
        try:
            return cmd_toggle(args.focus)
        except Exception:
            (HERDR_DIR / ".drawer-error.log").write_text(traceback.format_exc(), encoding="utf-8")
            return 1
    return cmd_view(args.focus, args.pane, args.cwd, args.once)


if __name__ == "__main__":
    raise SystemExit(main())
