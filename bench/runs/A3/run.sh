#!/usr/bin/env bash
# Instala as dependências (em .venv) e sobe o servidor.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

is_py312() { "$@" -c 'import sys; sys.exit(sys.version_info[:2] != (3, 12))' >/dev/null 2>&1; }

venv_python() {
  if [ -f .venv/Scripts/python.exe ]; then echo .venv/Scripts/python.exe; else echo .venv/bin/python; fi
}

if ! is_py312 "$(venv_python)"; then
  if is_py312 python3.12; then base=(python3.12)
  elif is_py312 python3; then base=(python3)
  elif is_py312 python; then base=(python)
  elif is_py312 py -3.12; then base=(py -3.12)
  else echo "Erro: Python 3.12 não encontrado." >&2; exit 1
  fi
  "${base[@]}" -m venv --clear .venv
fi
PY="$(venv_python)"

# Só reinstala quando requirements.txt muda.
if ! cmp -s requirements.txt .venv/requirements.installed; then
  "$PY" -m pip install --quiet --disable-pip-version-check -r requirements.txt
  cp requirements.txt .venv/requirements.installed
fi

exec "$PY" -m uvicorn app.main:create_app --factory \
  --host 127.0.0.1 --port "${PORT:-8000}" --timeout-graceful-shutdown 5
