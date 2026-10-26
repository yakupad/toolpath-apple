#!/bin/bash
# Installs the graphify CLI used by the project-level /graphify skill
# (.claude/skills/graphify). Cloud sessions only; local machines manage their own.
set -euo pipefail
[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || exit 0
command -v graphify >/dev/null 2>&1 || pip install -q "graphifyy==0.9.95"
