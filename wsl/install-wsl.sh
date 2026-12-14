#!/usr/bin/env bash
set -euo pipefail

SKIP_CLI=0
for arg in "$@"; do
    case "$arg" in
        --skip-cli) SKIP_CLI=1 ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
DEST="$HOME/.local/bin"
CFG_DIR="$HOME/.config"

mkdir -p "$DEST" "$CFG_DIR"

if [ "$SKIP_CLI" -eq 0 ]; then
    ARCH="$(uname -m)"
    if [ "$ARCH" != "x86_64" ]; then
        echo "Warning: CLI auto-download supports x86_64 Linux (found $ARCH). Skipping binary downloads; use --skip-cli or install manually." >&2
    else
        TMP="$(mktemp -d)"
        trap 'rm -rf "$TMP"' EXIT
        python3 - "$DEST" "$TMP" <<'PY'
import json
import os
import re
import shutil
import stat
import sys
import tarfile
import urllib.request

dest_dir, tmp_dir = sys.argv[1], sys.argv[2]

SPECS = [
    ("starship/starship", r"^starship-x86_64-unknown-linux-musl\.tar\.gz$", "starship"),
    ("ajeetdsouza/zoxide", r"^zoxide-.*-x86_64-unknown-linux-musl\.tar\.gz$", "zoxide"),
    ("junegunn/fzf", r"^fzf-.*-linux_amd64\.tar\.gz$", "fzf"),
    ("eza-community/eza", r"^eza_x86_64-unknown-linux-(musl|gnu)\.tar\.gz$", "eza"),
    ("sharkdp/bat", r"^bat-.*-x86_64-unknown-linux-musl\.tar\.gz$", "bat"),
    ("BurntSushi/ripgrep", r"^ripgrep-.*-x86_64-unknown-linux-musl\.tar\.gz$", "rg"),
    ("sharkdp/fd", r"^fd-.*-x86_64-unknown-linux-musl\.tar\.gz$", "fd"),
]

HEADERS = {
    "User-Agent": "wezterm-herdr-wsl-installer",
    "Accept": "application/vnd.github+json",
}

for repo, pattern, bin_name in SPECS:
    api_url = f"https://api.github.com/repos/{repo}/releases/latest"
    req = urllib.request.Request(api_url, headers=HEADERS)
    with urllib.request.urlopen(req, timeout=30) as resp:
        rel = json.loads(resp.read().decode("utf-8"))
    assets = rel.get("assets", [])
    match = next((a for a in assets if re.match(pattern, a.get("name", ""))), None)
    if not match:
        raise RuntimeError(f"No matching asset for {repo} ({pattern})")

    dl_url = match["browser_download_url"]
    tgz_path = os.path.join(tmp_dir, match["name"])
    print(f"Downloading {bin_name}: {dl_url}", flush=True)
    dreq = urllib.request.Request(dl_url, headers={"User-Agent": "wezterm-herdr-wsl-installer"})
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
    fi
fi

tr -d '\r' < "$REPO_ROOT/starship/starship.toml" > "$CFG_DIR/starship.toml"

BASHRC="$HOME/.bashrc"
touch "$BASHRC"
if [ ! -f "$HOME/.bashrc.wezterm-herdr.bak" ]; then
    cp "$BASHRC" "$HOME/.bashrc.wezterm-herdr.bak"
fi

BLOCK_FILE="$SCRIPT_DIR/bashrc-graphite.sh"
python3 - "$BASHRC" "$BLOCK_FILE" <<'PY'
import pathlib, re, sys

bashrc = pathlib.Path(sys.argv[1])
block = pathlib.Path(sys.argv[2]).read_text(encoding="utf-8").replace("\r\n", "\n").strip() + "\n"
text = bashrc.read_text(encoding="utf-8").replace("\r\n", "\n")

START = "# >>> graphite-terminal-sync >>>"
END = "# <<< graphite-terminal-sync <<<"
pattern = re.compile(rf"\n?{re.escape(START)}.*?{re.escape(END)}\n?", re.DOTALL)
text = re.sub(pattern, "\n", text).rstrip() + "\n\n"
bashrc.write_text(text + block, encoding="utf-8", newline="\n")
PY

echo "WSL sync complete. Run 'source ~/.bashrc' or open a new WSL tab."