#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

is_312() {
    "$@" -c 'import sys; sys.exit(sys.version_info[:2] != (3, 12))' >/dev/null 2>&1
}

venv_python() {
    if [ -x .venv/bin/python ]; then
        echo .venv/bin/python
    elif [ -x .venv/Scripts/python.exe ]; then
        echo .venv/Scripts/python.exe
    else
        return 1
    fi
}

if ! python="$(venv_python)"; then
    for candidate in python3.12 python3 python "py -3.12" "py -V:Astral/CPython3.12.16"; do
        # Sem aspas de propósito: "py -3.12" são duas palavras.
        if is_312 $candidate; then
            $candidate -m venv .venv
            break
        fi
    done
    python="$(venv_python)" || { echo "Python 3.12 não encontrado." >&2; exit 1; }
fi
is_312 "$python" || { echo ".venv não usa Python 3.12; apague-a e rode de novo." >&2; exit 1; }

if ! cmp -s requirements.txt .venv/requirements.txt; then
    "$python" -m pip install --disable-pip-version-check -r requirements.txt
    cp requirements.txt .venv/requirements.txt
fi

exec "$python" -m uvicorn --factory app.main:create_app --host 127.0.0.1 --port "${PORT:-8000}"
