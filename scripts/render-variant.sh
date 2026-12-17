#!/usr/bin/env bash
# Render variant.env into k8s/, Terraform variables and the CI policy file.
# Usage: scripts/render-variant.sh [--check]
set -euo pipefail
cd "$(dirname "$0")/.."
py=python3
command -v python3 >/dev/null 2>&1 || py=python   # Git Bash on Windows
exec "$py" scripts/render_variant.py "$@"
