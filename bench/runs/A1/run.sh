#!/usr/bin/env bash
# Instala as dependências (em .venv) e sobe o servidor.
set -euo pipefail
cd "$(dirname "$0")"

is_312() { "$@" -c 'import sys; sys.exit(sys.version_info[:2] != (3, 12))' >/dev/null 2>&1; }

venv_python() {
  if [ -x .venv/bin/python ]; then echo .venv/bin/python; else echo .venv/Scripts/python.exe; fi
}

if ! is_312 "$(venv_python)"; then
  if is_312 python3.12; then base=(python3.12)
  elif is_312 python3; then base=(python3)
  elif is_312 python; then base=(python)
  elif is_312 py -3.12; then base=(py -3.12)
  else
    echo "Erro: Python 3.12 não encontrado." >&2
    exit 1
  fi
  echo "Criando .venv..."
  "${base[@]}" -m venv --clear .venv
fi
PY="$(venv_python)"

# Só reinstala quando requirements.txt muda.
if ! cmp -s requirements.txt .venv/requirements.installed; then
  echo "Instalando dependências..."
  "$PY" -m pip install --quiet --disable-pip-version-check -r requirements.txt
  cp requirements.txt .venv/requirements.installed
fi

exec "$PY" -m app
