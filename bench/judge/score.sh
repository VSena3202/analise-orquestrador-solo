#!/bin/bash
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
exec "$here/../../.venv/Scripts/python.exe" "$here/score.py" "$1"
