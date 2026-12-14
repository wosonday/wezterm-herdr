#!/usr/bin/env bash
set -euo pipefail

INSTALL_CLI=0
INSTALL_FONTS=0
NO_BACKUP=0
DRY_RUN=0

for arg in "$@"; do
    case "$arg" in
        --install-cli)   INSTALL_CLI=1 ;;
        --install-fonts) INSTALL_FONTS=1 ;;
        --no-backup)     NO_BACKUP=1 ;;
        --dry-run)       DRY_RUN=1 ;;
        -h|--help)
            cat <<'USAGE'
Usage: ./install-linux.sh [OPTIONS]
  --install-cli    Download starship, zoxide, fzf, eza, bat, rg, fd into ~/.local/bin (no sudo)
  --install-fonts  Download JetBrains Mono & Geist fonts into ~/.local/share/fonts (no sudo)
  --no-backup      Skip backing up existing configs
  --dry-run        Print planned actions without modifying any files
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
TREE_TARGET="$XDG_CFG/herdr/agents_tree.py"
AGENTS_TARGET="$XDG_CFG/herdr/herdr_agents.py"
STARSHIP_TARGET="$XDG_CFG/starship.toml"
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
echo "  AgentsTree: $TREE_TARGET"
echo "  Agents    : $AGENTS_TARGET"
echo "  Starship  : $STARSHIP_TARGET"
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
        [ -f "$TREE_TARGET" ] && cp "$TREE_TARGET" "$BACKUP_DIR/agents_tree.py"
        [ -f "$AGENTS_TARGET" ] && cp "$AGENTS_TARGET" "$BACKUP_DIR/herdr_agents.py"
        [ -f "$STARSHIP_TARGET" ] && cp "$STARSHIP_TARGET" "$BACKUP_DIR/starship.toml"
        [ -f "$BASHRC_TARGET" ] && cp "$BASHRC_TARGET" "$BACKUP_DIR/.bashrc"
        [ -f "$ZSHRC_TARGET" ] && cp "$ZSHRC_TARGET" "$BACKUP_DIR/.zshrc"
    fi
fi

echo "==> Deploying dotfiles"
if [ "$DRY_RUN" -eq 1 ]; then
    echo "  [DryRun] Copy wezterm/.wezterm.lua -> $WEZTERM_TARGET"
    echo "  [DryRun] Render herdr/config.toml -> $HERDR_CFG_TARGET"
    echo "  [DryRun] Copy herdr/right_drawer.py -> $DRAWER_TARGET"
    echo "  [DryRun] Copy herdr/agents_tree.py -> $TREE_TARGET"
    echo "  [DryRun] Copy herdr/herdr_agents.py -> $AGENTS_TARGET"
    echo "  [DryRun] Copy starship/starship.toml -> $STARSHIP_TARGET"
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
tr -d '\r' < "$SCRIPT_DIR/herdr/agents_tree.py" > "$TREE_TARGET"
chmod +x "$TREE_TARGET"
tr -d '\r' < "$SCRIPT_DIR/herdr/herdr_agents.py" > "$AGENTS_TARGET"
chmod +x "$AGENTS_TARGET"
tr -d '\r' < "$SCRIPT_DIR/starship/starship.toml" > "$STARSHIP_TARGET"

if [ -n "$PYTHON_BIN" ]; then
    "$PYTHON_BIN" - "$SCRIPT_DIR/herdr/config.toml" "$HERDR_CFG_TARGET" "$DEFAULT_SHELL" "$PYTHON_FOR_HERDR" "$DRAWER_TARGET" "$TREE_TARGET" <<'PY'
import pathlib, shlex, sys

src, dst, default_shell, py_exe, drawer, tree = sys.argv[1:7]
text = pathlib.Path(src).read_text(encoding="utf-8").replace("\r\n", "\n")
text = (
    text.replace("{{DEFAULT_SHELL}}", default_shell)
        .replace("{{PYTHON_EXE}}", shlex.quote(py_exe))
        .replace("{{RIGHT_DRAWER_PY}}", shlex.quote(drawer))
        .replace("{{AGENTS_TREE_PY}}", shlex.quote(tree))
)
pathlib.Path(dst).write_text(text, encoding="utf-8", newline="\n")
PY
else
    tr -d '\r' < "$SCRIPT_DIR/herdr/config.toml" | \
        sed -e "s|{{DEFAULT_SHELL}}|$DEFAULT_SHELL|g" \
            -e "s|{{PYTHON_EXE}}|$PYTHON_FOR_HERDR|g" \
            -e "s|{{RIGHT_DRAWER_PY}}|$DRAWER_TARGET|g" \
            -e "s|{{AGENTS_TREE_PY}}|$TREE_TARGET|g" > "$HERDR_CFG_TARGET"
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
    "$PYTHON_BIN" -m py_compile "$DRAWER_TARGET"
    echo "  drawer py_compile : OK"
fi

echo
echo "Done! Open a new WezTerm window / shell (or run 'source ~/.bashrc') to apply."