#!/usr/bin/env bash
# Prepara o ambiente virtual (só quando necessário) e sobe o servidor.
set -euo pipefail
cd "$(dirname "$0")"

is_312() { "$@" -c 'import sys; sys.exit(sys.version_info[:2] != (3, 12))' >/dev/null 2>&1; }

venv_python() {
  if [ -x .venv/Scripts/python.exe ]; then echo .venv/Scripts/python.exe; else echo .venv/bin/python; fi
}

if ! is_312 "$(venv_python)"; then
  if is_312 python3.12; then base=(python3.12)
  elif is_312 python3; then base=(python3)
  elif is_312 python; then base=(python)
  elif is_312 py -3.12; then base=(py -3.12)
  else echo "Python 3.12 não encontrado." >&2; exit 1
  fi
  "${base[@]}" -m venv --clear .venv
fi
PY="$(venv_python)"

# A cópia do requirements marca a última instalação concluída.
if ! cmp -s requirements.txt .venv/installed.txt; then
  "$PY" -m pip install --quiet --disable-pip-version-check -r requirements.txt
  cp requirements.txt .venv/installed.txt
fi

exec "$PY" -m uvicorn app.main:create_app --factory \
  --host "${HOST:-127.0.0.1}" --port "${PORT:-8000}" --timeout-graceful-shutdown 3
