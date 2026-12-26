#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! "$DIR/.venv/bin/python" -m pip --version >/dev/null 2>&1; then
    python3 -m venv --clear "$DIR/.venv"
fi

REQ="$DIR/requirements.txt"
HASH_FILE="$DIR/.venv/.requirements.sha256"
new_hash="$(sha256sum "$REQ" | cut -d' ' -f1)"
old_hash="$(cat "$HASH_FILE" 2>/dev/null || true)"

if [ "$new_hash" != "$old_hash" ]; then
    "$DIR/.venv/bin/python" -m pip install -r "$REQ"
    printf '%s\n' "$new_hash" > "$HASH_FILE"
fi

PORT="${PORT:-8000}"
DB_PATH="${DB_PATH:-$DIR/data/app.db}"
export DB_PATH
mkdir -p "$(dirname "$DB_PATH")"

exec "$DIR/.venv/bin/python" -m uvicorn app.main:app --app-dir "$DIR" --host 0.0.0.0 --port "$PORT" --workers 1
