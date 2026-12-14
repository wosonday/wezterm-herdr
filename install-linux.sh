#!/usr/bin/env bash
set -euo pipefail

INSTALL_CLI=0
INSTALL_FONTS=0
SKIP_HERDR_APP=0
INSTALL_HERDR_APP_KEYS=0
NO_BACKUP=0
DRY_RUN=0

for arg in "$@"; do
    case "$arg" in
        --install-cli)           INSTALL_CLI=1 ;;
        --install-fonts)         INSTALL_FONTS=1 ;;
        --skip-herdr-app)        SKIP_HERDR_APP=1 ;;
        --install-herdr-app-keys) INSTALL_HERDR_APP_KEYS=1 ;;
        --no-backup)             NO_BACKUP=1 ;;
        --dry-run)               DRY_RUN=1 ;;
        -h|--help)
            cat <<'USAGE'
Usage: ./install-linux.sh [OPTIONS]
  --install-cli            Download starship, zoxide, fzf, eza, bat, rg, fd into ~/.local/bin (no sudo)
  --install-fonts          Download JetBrains Mono & Geist fonts into ~/.local/share/fonts (no sudo)
  --skip-herdr-app         Skip deploying Herdr Desktop App settings.json
  --install-herdr-app-keys Also deploy reference herdr-app/keys.json (opts out of auto shortcut upgrades)
  --no-backup              Skip backing up existing configs
  --dry-run                Print planned actions without modifying any files
USAGE
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
XDG_CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
WEZTERM_TARGET="$XDG_CFG/wezterm/wezterm.lua"
HERDR_CFG_TARGET="$XDG_CFG/herdr/config.toml"
DRAWER_TARGET="$XDG_CFG/herdr/right_drawer.py"
AGENTS_TARGET="$XDG_CFG/herdr/herdr_agents.py"
STARSHIP_TARGET="$XDG_CFG/starship.toml"
HERDR_APP_DIR="${HERDR_APP_HOME:-$XDG_CFG/herdr-app}"
HERDR_APP_SETTINGS="$HERDR_APP_DIR/settings.json"
HERDR_APP_KEYS="$HERDR_APP_DIR/keys.json"
BASHRC_TARGET="$HOME/.bashrc"
ZSHRC_TARGET="$HOME/.zshrc"

DEFAULT_SHELL="${SHELL:-/bin/bash}"
PYTHON_EXE="$(command -v python3 || command -v python || true)"
if [ -z "$PYTHON_EXE" ]; then
    echo "Warning: python3 not found on PATH; Herdr drawer bindings will reference 'python3'." >&2
    PYTHON_FOR_HERDR="python3"
    PYTHON_BIN=""
else
    PYTHON_FOR_HERDR="$PYTHON_EXE"
    PYTHON_BIN="$PYTHON_EXE"
fi

echo "==> Target paths resolved"
echo "  WezTerm   : $WEZTERM_TARGET"
echo "  HerdrCfg  : $HERDR_CFG_TARGET"
echo "  Drawer    : $DRAWER_TARGET"
echo "  Agents    : $AGENTS_TARGET"
echo "  Starship  : $STARSHIP_TARGET"
if [ "$SKIP_HERDR_APP" -eq 0 ]; then
    echo "  HerdrApp  : $HERDR_APP_SETTINGS"
    if [ "$INSTALL_HERDR_APP_KEYS" -eq 1 ]; then
        echo "  HerdrKeys : $HERDR_APP_KEYS"
    else
        echo "  HerdrKeys : (skipped by default; pass --install-herdr-app-keys to deploy)"
    fi
fi
echo "  Bashrc    : $BASHRC_TARGET"
if [ -f "$ZSHRC_TARGET" ] || [ "$(basename "$DEFAULT_SHELL")" = "zsh" ]; then
    echo "  Zshrc     : $ZSHRC_TARGET"
fi
echo "  Shell     : $DEFAULT_SHELL"
echo "  Python3   : $PYTHON_FOR_HERDR"

if [ "$INSTALL_CLI" -eq 1 ]; then
    ARCH="$(uname -m)"
    echo "==> Installing Linux CLI tools into $HOME/.local/bin ($ARCH)"
    if [ "$DRY_RUN" -eq 1 ]; then
        echo "  [DryRun] Would download starship, zoxide, fzf, eza, bat, rg, fd into $HOME/.local/bin"
    elif [ -z "$PYTHON_BIN" ]; then
        echo "Error: python3 is required for --install-cli." >&2
        exit 1
    else
        mkdir -p "$HOME/.local/bin"
        TMP_CLI="$(mktemp -d)"
        "$PYTHON_BIN" - "$HOME/.local/bin" "$TMP_CLI" "$ARCH" <<'PY'
import json
import os
import re
import shutil
import stat
import sys
import tarfile
import urllib.request

dest_dir, tmp_dir, arch = sys.argv[1], sys.argv[2], sys.argv[3]

if arch in ("x86_64", "amd64"):
    specs = [
        ("starship/starship", r"^starship-x86_64-unknown-linux-musl\.tar\.gz$", "starship"),
        ("ajeetdsouza/zoxide", r"^zoxide-.*-x86_64-unknown-linux-musl\.tar\.gz$", "zoxide"),
        ("junegunn/fzf", r"^fzf-.*-linux_amd64\.tar\.gz$", "fzf"),
        ("eza-community/eza", r"^eza_x86_64-unknown-linux-(musl|gnu)\.tar\.gz$", "eza"),
        ("sharkdp/bat", r"^bat-.*-x86_64-unknown-linux-musl\.tar\.gz$", "bat"),
        ("BurntSushi/ripgrep", r"^ripgrep-.*-x86_64-unknown-linux-musl\.tar\.gz$", "rg"),
        ("sharkdp/fd", r"^fd-.*-x86_64-unknown-linux-musl\.tar\.gz$", "fd"),
    ]
elif arch in ("aarch64", "arm64"):
    specs = [
        ("starship/starship", r"^starship-aarch64-unknown-linux-musl\.tar\.gz$", "starship"),
        ("ajeetdsouza/zoxide", r"^zoxide-.*-aarch64-unknown-linux-musl\.tar\.gz$", "zoxide"),
        ("junegunn/fzf", r"^fzf-.*-linux_arm64\.tar\.gz$", "fzf"),
        ("eza-community/eza", r"^eza_aarch64-unknown-linux-(musl|gnu)\.tar\.gz$", "eza"),
        ("sharkdp/bat", r"^bat-.*-aarch64-unknown-linux-(musl|gnu)\.tar\.gz$", "bat"),
        ("BurntSushi/ripgrep", r"^ripgrep-.*-aarch64-unknown-linux-(musl|gnu)\.tar\.gz$", "rg"),
        ("sharkdp/fd", r"^fd-.*-aarch64-unknown-linux-(musl|gnu)\.tar\.gz$", "fd"),
    ]
else:
    raise RuntimeError(f"Unsupported architecture: {arch}")

headers = {
    "User-Agent": "wezterm-herdr-linux-installer",
    "Accept": "application/vnd.github+json",
}

for repo, pattern, bin_name in specs:
    req = urllib.request.Request(f"https://api.github.com/repos/{repo}/releases/latest", headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        rel = json.loads(resp.read().decode("utf-8"))
    assets = rel.get("assets", [])
    match = next((a for a in assets if re.match(pattern, a.get("name", ""))), None)
    if not match:
        raise RuntimeError(f"No matching asset for {repo} ({pattern})")
    tgz_path = os.path.join(tmp_dir, match["name"])
    print(f"  Downloading {bin_name} ({match['name']})...", flush=True)
    dreq = urllib.request.Request(match["browser_download_url"], headers={"User-Agent": "wezterm-herdr-linux-installer"})
    with urllib.request.urlopen(dreq, timeout=60) as dresp, open(tgz_path, "wb") as out:
        shutil.copyfileobj(dresp, out)
    found = False
    with tarfile.open(tgz_path, "r:gz") as tf:
        for member in tf.getmembers():
            if member.isfile() and os.path.basename(member.name) == bin_name:
                target = os.path.join(dest_dir, bin_name)
                src = tf.extractfile(member)
                if src is None:
                    continue
                with src, open(target, "wb") as dst:
                    shutil.copyfileobj(src, dst)
                os.chmod(target, os.stat(target).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
                found = True
                break
    if not found:
        raise RuntimeError(f"Binary {bin_name} not found inside {match['name']}")
PY
        rm -rf "$TMP_CLI"
    fi
fi

if [ "$INSTALL_FONTS" -eq 1 ]; then
    FONT_DIR="$HOME/.local/share/fonts/wezterm-herdr"
    echo "==> Installing JetBrains Mono & Geist fonts into $FONT_DIR"
    if [ "$DRY_RUN" -eq 1 ]; then
        echo "  [DryRun] Would download JetBrains Mono and Geist into $FONT_DIR and refresh fc-cache"
    elif [ -z "$PYTHON_BIN" ]; then
        echo "Error: python3 is required for --install-fonts." >&2
        exit 1
    else
        mkdir -p "$FONT_DIR"
        TMP_FONTS="$(mktemp -d)"
        "$PYTHON_BIN" - "$FONT_DIR" "$TMP_FONTS" <<'PY'
import json
import os
import re
import shutil
import sys
import urllib.request
import zipfile

font_dir, tmp_dir = sys.argv[1], sys.argv[2]
headers = {
    "User-Agent": "wezterm-herdr-linux-installer",
    "Accept": "application/vnd.github+json",
}

FONT_SPECS = [
    ("JetBrains/JetBrainsMono", r"^JetBrainsMono-.*\.zip$", "jetbrains-mono"),
    ("vercel/geist-font", r"^Geist.*\.zip$", "geist"),
]

for repo, pattern, sub in FONT_SPECS:
    req = urllib.request.Request(f"https://api.github.com/repos/{repo}/releases/latest", headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        rel = json.loads(resp.read().decode("utf-8"))
    assets = rel.get("assets", [])
    match = next((a for a in assets if re.match(pattern, a.get("name", ""), re.IGNORECASE)), None)
    if not match:
        print(f"  Warning: no zip asset found for {repo}", file=sys.stderr)
        continue
    zip_path = os.path.join(tmp_dir, match["name"])
    print(f"  Downloading {sub} ({match['name']})...", flush=True)
    dreq = urllib.request.Request(match["browser_download_url"], headers={"User-Agent": "wezterm-herdr-linux-installer"})
    with urllib.request.urlopen(dreq, timeout=90) as dresp, open(zip_path, "wb") as out:
        shutil.copyfileobj(dresp, out)
    sub_dir = os.path.join(font_dir, sub)
    os.makedirs(sub_dir, exist_ok=True)
    with zipfile.ZipFile(zip_path) as zf:
        for info in zf.infolist():
            if info.is_dir():
                continue
            low = info.filename.lower()
            if not (low.endswith(".ttf") or low.endswith(".otf")):
                continue
            if "woff" in low or "/webfonts/" in low:
                continue
            out_path = os.path.join(sub_dir, os.path.basename(info.filename))
            with zf.open(info) as src, open(out_path, "wb") as dst:
                shutil.copyfileobj(src, dst)
PY
        rm -rf "$TMP_FONTS"
        if command -v fc-cache >/dev/null 2>&1; then
            fc-cache -f "$FONT_DIR" || true
        fi
    fi
fi

if [ "$NO_BACKUP" -eq 0 ]; then
    BACKUP_DIR="$HOME/.wezterm-herdr-backups/$(date +%Y%m%d-%H%M%S)"
    echo "==> Backing up existing configs -> $BACKUP_DIR"
    if [ "$DRY_RUN" -eq 1 ]; then
        echo "  [DryRun] Would back up existing target files if present."
    else
        mkdir -p "$BACKUP_DIR"
        [ -f "$WEZTERM_TARGET" ] && cp "$WEZTERM_TARGET" "$BACKUP_DIR/wezterm.lua"
        [ -f "$HERDR_CFG_TARGET" ] && cp "$HERDR_CFG_TARGET" "$BACKUP_DIR/herdr-config.toml"
        [ -f "$DRAWER_TARGET" ] && cp "$DRAWER_TARGET" "$BACKUP_DIR/right_drawer.py"
        [ -f "$AGENTS_TARGET" ] && cp "$AGENTS_TARGET" "$BACKUP_DIR/herdr_agents.py"
        [ -f "$STARSHIP_TARGET" ] && cp "$STARSHIP_TARGET" "$BACKUP_DIR/starship.toml"
        if [ "$SKIP_HERDR_APP" -eq 0 ]; then
            [ -f "$HERDR_APP_SETTINGS" ] && cp "$HERDR_APP_SETTINGS" "$BACKUP_DIR/herdr-app-settings.json"
            if [ "$INSTALL_HERDR_APP_KEYS" -eq 1 ] && [ -f "$HERDR_APP_KEYS" ]; then
                cp "$HERDR_APP_KEYS" "$BACKUP_DIR/herdr-app-keys.json"
            fi
        fi
        [ -f "$BASHRC_TARGET" ] && cp "$BASHRC_TARGET" "$BACKUP_DIR/.bashrc"
        [ -f "$ZSHRC_TARGET" ] && cp "$ZSHRC_TARGET" "$BACKUP_DIR/.zshrc"
    fi
fi

echo "==> Deploying dotfiles"
if [ "$DRY_RUN" -eq 1 ]; then
    echo "  [DryRun] Copy wezterm/.wezterm.lua -> $WEZTERM_TARGET"
    echo "  [DryRun] Render herdr/config.toml -> $HERDR_CFG_TARGET"
    echo "  [DryRun] Copy herdr/right_drawer.py -> $DRAWER_TARGET"
    echo "  [DryRun] Copy herdr/herdr_agents.py -> $AGENTS_TARGET"
    echo "  [DryRun] Copy starship/starship.toml -> $STARSHIP_TARGET"
    if [ "$SKIP_HERDR_APP" -eq 0 ]; then
        echo "  [DryRun] Merge herdr-app/settings.json -> $HERDR_APP_SETTINGS"
        if [ "$INSTALL_HERDR_APP_KEYS" -eq 1 ]; then
            echo "  [DryRun] Copy herdr-app/keys.json -> $HERDR_APP_KEYS"
        fi
    fi
    echo "  [DryRun] Inject Graphite block into $BASHRC_TARGET"
    if [ -f "$ZSHRC_TARGET" ] || [ "$(basename "$DEFAULT_SHELL")" = "zsh" ]; then
        echo "  [DryRun] Inject Graphite block into $ZSHRC_TARGET"
    fi
    exit 0
fi

mkdir -p "$(dirname "$WEZTERM_TARGET")" "$(dirname "$HERDR_CFG_TARGET")" "$(dirname "$STARSHIP_TARGET")"

tr -d '\r' < "$SCRIPT_DIR/wezterm/.wezterm.lua" > "$WEZTERM_TARGET"
tr -d '\r' < "$SCRIPT_DIR/herdr/right_drawer.py" > "$DRAWER_TARGET"
chmod +x "$DRAWER_TARGET"
tr -d '\r' < "$SCRIPT_DIR/herdr/herdr_agents.py" > "$AGENTS_TARGET"
chmod +x "$AGENTS_TARGET"
tr -d '\r' < "$SCRIPT_DIR/starship/starship.toml" > "$STARSHIP_TARGET"

if [ "$SKIP_HERDR_APP" -eq 0 ]; then
    mkdir -p "$HERDR_APP_DIR"
    if [ -n "$PYTHON_BIN" ]; then
        "$PYTHON_BIN" - "$SCRIPT_DIR/herdr-app/settings.json" "$HERDR_APP_SETTINGS" <<'PY'
import json
import os
import pathlib
import stat
import sys

def deep_merge(base, overlay):
    out = dict(base)
    for k, v in overlay.items():
        if isinstance(out.get(k), dict) and isinstance(v, dict):
            out[k] = deep_merge(out[k], v)
        else:
            out[k] = v
    return out

repo_path = pathlib.Path(sys.argv[1])
live_path = pathlib.Path(sys.argv[2])
repo_data = json.loads(repo_path.read_text(encoding="utf-8-sig"))
merged = repo_data
prev_mode = None
if live_path.exists():
    prev_mode = stat.S_IMODE(live_path.stat().st_mode)
    try:
        live_data = json.loads(live_path.read_text(encoding="utf-8-sig"))
    except json.JSONDecodeError as exc:
        raise SystemExit(f"Existing {live_path} contains invalid JSON ({exc}); aborting merge.")
    if not isinstance(live_data, dict):
        raise SystemExit(f"Existing {live_path} must contain a JSON object at top level; aborting merge.")
    merged = deep_merge(live_data, repo_data)

tmp_path = live_path.with_name(f".{live_path.name}.tmp.{os.getpid()}")
tmp_path.write_text(json.dumps(merged, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
if prev_mode is not None:
    os.chmod(tmp_path, prev_mode)
os.replace(tmp_path, live_path)
PY
    elif [ -f "$HERDR_APP_SETTINGS" ]; then
        echo "Warning: python3 not found; skipping merge of existing $HERDR_APP_SETTINGS to preserve machine-specific settings." >&2
    else
        tmp_settings="$HERDR_APP_DIR/.settings.json.tmp.$$"
        tr -d '\r' < "$SCRIPT_DIR/herdr-app/settings.json" > "$tmp_settings"
        mv -f "$tmp_settings" "$HERDR_APP_SETTINGS"
    fi

    if [ "$INSTALL_HERDR_APP_KEYS" -eq 1 ]; then
        if [ -n "$PYTHON_BIN" ]; then
            "$PYTHON_BIN" -m json.tool "$SCRIPT_DIR/herdr-app/keys.json" >/dev/null
        fi
        tmp_keys="$HERDR_APP_DIR/.keys.json.tmp.$$"
        tr -d '\r' < "$SCRIPT_DIR/herdr-app/keys.json" > "$tmp_keys"
        if [ -f "$HERDR_APP_KEYS" ]; then
            chmod --reference="$HERDR_APP_KEYS" "$tmp_keys" 2>/dev/null || true
        fi
        mv -f "$tmp_keys" "$HERDR_APP_KEYS"
    fi
fi

if [ -n "$PYTHON_BIN" ]; then
    "$PYTHON_BIN" - "$SCRIPT_DIR/herdr/config.toml" "$HERDR_CFG_TARGET" "$DEFAULT_SHELL" "$PYTHON_FOR_HERDR" "$DRAWER_TARGET" <<'PY'
import pathlib, shlex, sys

src, dst, default_shell, py_exe, drawer = sys.argv[1:6]
text = pathlib.Path(src).read_text(encoding="utf-8").replace("\r\n", "\n")
text = (
    text.replace("{{DEFAULT_SHELL}}", default_shell)
        .replace("{{PYTHON_EXE}}", shlex.quote(py_exe))
        .replace("{{RIGHT_DRAWER_PY}}", shlex.quote(drawer))
)
pathlib.Path(dst).write_text(text, encoding="utf-8", newline="\n")
PY
else
    tr -d '\r' < "$SCRIPT_DIR/herdr/config.toml" | \
        sed -e "s|{{DEFAULT_SHELL}}|$DEFAULT_SHELL|g" \
            -e "s|{{PYTHON_EXE}}|$PYTHON_FOR_HERDR|g" \
            -e "s|{{RIGHT_DRAWER_PY}}|$DRAWER_TARGET|g" > "$HERDR_CFG_TARGET"
fi

inject_rc() {
    local rc_file="$1"
    local block_file="$2"
    touch "$rc_file"
    if [ -n "$PYTHON_BIN" ]; then
        "$PYTHON_BIN" - "$rc_file" "$block_file" <<'PY'
import pathlib, re, sys

rc = pathlib.Path(sys.argv[1])
block = pathlib.Path(sys.argv[2]).read_text(encoding="utf-8").replace("\r\n", "\n").strip() + "\n"
text = rc.read_text(encoding="utf-8").replace("\r\n", "\n")

START = "# >>> graphite-terminal-sync >>>"
END = "# <<< graphite-terminal-sync <<<"
pattern = re.compile(rf"\n?{re.escape(START)}.*?{re.escape(END)}\n?", re.DOTALL)
text = re.sub(pattern, "\n", text).rstrip() + "\n\n"
rc.write_text(text + block, encoding="utf-8", newline="\n")
PY
    else
        if ! grep -q "# >>> graphite-terminal-sync >>>" "$rc_file"; then
            printf "\n" >> "$rc_file"
            tr -d '\r' < "$block_file" >> "$rc_file"
        fi
    fi
}

inject_rc "$BASHRC_TARGET" "$SCRIPT_DIR/wsl/bashrc-graphite.sh"
if [ -f "$ZSHRC_TARGET" ] || [ "$(basename "$DEFAULT_SHELL")" = "zsh" ]; then
    inject_rc "$ZSHRC_TARGET" "$SCRIPT_DIR/shell/zshrc-graphite.sh"
fi

echo "==> Verification"
if command -v wezterm >/dev/null 2>&1; then
    if wezterm --config-file "$WEZTERM_TARGET" show-keys >/dev/null 2>&1; then
        echo "  wezterm show-keys : OK"
    else
        echo "  wezterm show-keys : FAILED"
    fi
fi
if command -v herdr >/dev/null 2>&1; then
    echo "  herdr config check: $(herdr config check 2>&1 | tr '\n' ' ')"
fi
if [ -n "$PYTHON_BIN" ]; then
    "$PYTHON_BIN" -m py_compile "$DRAWER_TARGET" "$AGENTS_TARGET"
    echo "  herdr py_compile  : OK"
    if [ "$SKIP_HERDR_APP" -eq 0 ]; then
        if "$PYTHON_BIN" -m json.tool "$HERDR_APP_SETTINGS" >/dev/null 2>&1; then
            echo "  herdr-app settings: OK"
        else
            echo "  herdr-app settings: FAILED"
        fi
        if [ "$INSTALL_HERDR_APP_KEYS" -eq 1 ]; then
            if "$PYTHON_BIN" -m json.tool "$HERDR_APP_KEYS" >/dev/null 2>&1; then
                echo "  herdr-app keys    : OK"
            else
                echo "  herdr-app keys    : FAILED"
            fi
        fi
    fi
fi
if [ "$SKIP_HERDR_APP" -eq 0 ] && command -v herdr-app >/dev/null 2>&1; then
    if herdr-app status >/dev/null 2>&1; then
        echo "  herdr-app status  : OK (running)"
    else
        echo "  herdr-app status  : not running"
    fi
fi

echo
echo "Done! Open a new WezTerm window / shell (or run 'source ~/.bashrc') to apply."