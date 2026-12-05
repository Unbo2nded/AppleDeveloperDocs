#!/bin/bash
# Runs one of the plugin's hooks: run-hook.sh session-brief | subagent-brief | edit-check
# A hook must never get in a session's way, so whatever goes wrong here ends quietly with status 0.
set -euo pipefail

# The documentation server runs on macOS only, so there is nothing to point an agent at elsewhere.
[ "$(uname -s)" = "Darwin" ] || exit 0
# /usr/bin/python3 exists on every Mac, but without Xcode or the Command Line Tools it only puts up a
# dialog offering to install them. The server needs them too.
xcode-select -p >/dev/null 2>&1 || exit 0

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)" || exit 0
python3 "$root/hooks/apple-project.py" "$@" || exit 0
