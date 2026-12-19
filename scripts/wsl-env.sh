#!/usr/bin/env bash
# Helper for Windows wrappers: print the WSL path of the project root.
# Usage (from Git Bash / CMD / PowerShell wrappers): scripts/wsl-env.sh
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
# Convert a Windows drive path (C:/...) to a WSL path (/mnt/c/...).
if command -v wslpath >/dev/null 2>&1; then
    wslpath -a "$ROOT"
else
    p="$ROOT"
    drive="$(printf '%s' "$p" | cut -c1 | tr 'A-Z' 'a-z')"
    rest="$(printf '%s' "$p" | cut -c3- | tr '\\' '/')"
    printf '/mnt/%s%s\n' "$drive" "$rest"
fi
