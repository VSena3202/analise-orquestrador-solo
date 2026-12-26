#!/usr/bin/env bash
# Instala as dependências (somente quando preciso) e sobe o servidor.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV="$ROOT/.venv"
PY="$VENV/bin/python"
STAMP="$VENV/requirements.installed"

if ! "$PY" -c "import fastapi, uvicorn" 2>/dev/null \
    || ! cmp -s "$ROOT/requirements.txt" "$STAMP"; then
  BASE_PY="$(command -v python3.12 || command -v python3)"
  "$BASE_PY" -m venv --clear "$VENV"
  "$PY" -m pip install --quiet --disable-pip-version-check -r "$ROOT/requirements.txt"
  cp "$ROOT/requirements.txt" "$STAMP"
fi

export DB_PATH="${DB_PATH:-$ROOT/data/producao.db}"
exec "$PY" -m uvicorn app.main:app --app-dir "$ROOT" --host "${HOST:-0.0.0.0}" --port "${PORT:-8000}"
