"""Portable Herdr AGENTS sidebar helper for agent brand logos and subagent rows."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

AGENT_LOGOS: dict[str, str] = {
    "agy": "✦ agy",
    "codex": "❁ codex",
    "claude": "✺ claude",
    "opencode": "▣ opencode",
    "gemini": "✧ gemini",
    "cursor": "󰇀 cursor",
}

DEFAULT_AGENT_GLYPH = "◈"
DEFAULT_SUBAGENT_GLYPH = "◇"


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


SUBAGENTS_FILE = _default_herdr_dir() / ".agents-subagents.json"


def _load_subagents() -> dict:
    if not SUBAGENTS_FILE.exists():
        return {}
    try:
        data = json.loads(SUBAGENTS_FILE.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def _save_subagents(data: dict) -> None:
    SUBAGENTS_FILE.parent.mkdir(parents=True, exist_ok=True)
    SUBAGENTS_FILE.write_text(json.dumps(data, indent=2), encoding="utf-8")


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
    return subprocess.run(args, **kwargs)


def _herdr_json(hb: str, args: list[str]) -> dict:
    res = _run([hb, *args])
    if res.returncode != 0:
        raise RuntimeError(res.stderr.strip() or res.stdout.strip() or f"herdr exited {res.returncode}")
    return json.loads(res.stdout)


def _focused_pane_id(hb: str) -> str:
    data = _herdr_json(hb, ["pane", "current"]).get("result", {})
    pane_obj = data.get("pane") or {}
    pid = pane_obj.get("pane_id") or data.get("pane_id")
    if not pid:
        panes = _herdr_json(hb, ["pane", "list"]).get("result", {}).get("panes", [])
        for p in panes:
            if p.get("focused"):
                pid = p.get("pane_id")
                break
    if not pid:
        raise RuntimeError("No focused Herdr pane found")
    return pid


def cmd_sync(hb: str) -> int:
    panes = _herdr_json(hb, ["pane", "list"]).get("result", {}).get("panes", [])
    updated = 0
    for p in panes:
        agent = (p.get("agent") or "").strip()
        pid = p.get("pane_id")
        if not agent or not pid:
            continue
        label = AGENT_LOGOS.get(agent.lower(), f"{DEFAULT_AGENT_GLYPH} {agent}")
        res = _run([hb, "pane", "report-metadata", pid, "--source", "agent-badges", "--display-agent", label])
        if res.returncode != 0:
            sys.stderr.write(f"Failed on {pid}: {res.stderr.strip()}\n")
            return res.returncode
        updated += 1
        print(f"{pid}: {agent} -> {label}")
    if updated == 0:
        print("No active agent panes found.")
    return 0


def cmd_subagent_set(hb: str, name: str, pane_id: str | None, logo: str) -> int:
    pid = pane_id or _focused_pane_id(hb)
    val = f"    ↳ {logo} {name}"
    res = _run([hb, "pane", "report-metadata", pid, "--source", "agent-subagent", "--token", f"subagent={val}"])
    if res.returncode != 0:
        sys.stderr.write(res.stderr.strip() + "\n")
        return res.returncode
    subs = _load_subagents()
    subs[pid] = {"name": name, "logo": logo}
    _save_subagents(subs)
    print(f"{pid}: subagent -> {val.strip()}")
    return 0


def cmd_subagent_clear(hb: str, pane_id: str | None) -> int:
    pid = pane_id or _focused_pane_id(hb)
    res = _run([hb, "pane", "report-metadata", pid, "--source", "agent-subagent", "--clear-token", "subagent"])
    if res.returncode != 0:
        sys.stderr.write(res.stderr.strip() + "\n")
        return res.returncode
    subs = _load_subagents()
    subs.pop(pid, None)
    _save_subagents(subs)
    print(f"{pid}: subagent cleared")
    return 0


def cmd_rename(hb: str, panel_name: str, pane_id: str | None) -> int:
    pid = pane_id or _focused_pane_id(hb)
    res = _run([hb, "pane", "rename", pid, panel_name])
    if res.returncode != 0:
        sys.stderr.write(res.stderr.strip() + "\n")
        return res.returncode
    print(f"{pid}: renamed -> {panel_name}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Herdr AGENTS sidebar logos and subagent helper.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("sync", help="Attach brand logos to all active agent panes.")

    p_sub = sub.add_parser("subagent", help="Manage indented subagent label on an agent pane.")
    sub_actions = p_sub.add_subparsers(dest="action", required=True)

    p_set = sub_actions.add_parser("set", help="Set indented subagent label.")
    p_set.add_argument("name", help="Subagent display name.")
    p_set.add_argument("--pane", default=None, help="Target pane ID (default: focused pane).")
    p_set.add_argument("--logo", default=DEFAULT_SUBAGENT_GLYPH, help="Subagent icon glyph.")

    p_clr = sub_actions.add_parser("clear", help="Clear subagent label.")
    p_clr.add_argument("--pane", default=None, help="Target pane ID (default: focused pane).")

    p_ren = sub.add_parser("rename", help="Rename panel shown beside the agent name.")
    p_ren.add_argument("panel_name", help="Panel label.")
    p_ren.add_argument("--pane", default=None, help="Target pane ID (default: focused pane).")

    args = parser.parse_args(argv)
    hb = _detect_herdr_exe()
    if not hb:
        sys.stderr.write("herdr CLI not found on PATH.\n")
        return 1

    if args.cmd == "sync":
        return cmd_sync(hb)
    if args.cmd == "subagent":
        if args.action == "set":
            return cmd_subagent_set(hb, args.name, args.pane, args.logo)
        return cmd_subagent_clear(hb, args.pane)
    if args.cmd == "rename":
        return cmd_rename(hb, args.panel_name, args.pane)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())