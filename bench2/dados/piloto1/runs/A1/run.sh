#!/usr/bin/env bash
# Instala as dependências, se necessário, e sobe o servidor.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python="$root/.venv/bin/python"
stamp="$root/.venv/.requirements"

if ! cmp -s "$root/requirements.txt" "$stamp" || ! "$python" -c "import fastapi, uvicorn" 2>/dev/null
then
    base="$(command -v python3.12 || command -v python3)"
    "$python" -c "" 2>/dev/null || "$base" -m venv --clear "$root/.venv"
    "$python" -m pip install --quiet --disable-pip-version-check -r "$root/requirements.txt"
    cp "$root/requirements.txt" "$stamp"
fi

export DB_PATH="${DB_PATH:-$root/data/production.db}"
export PYTHONSAFEPATH=1
exec "$python" -m uvicorn --app-dir "$root" --factory app.main:create_app \
    --host "${HOST:-0.0.0.0}" --port "${PORT:-8000}"
