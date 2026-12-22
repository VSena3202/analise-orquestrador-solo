#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

is_312() {
    "$@" -c 'import sys; sys.exit(sys.version_info[:2] != (3, 12))' >/dev/null 2>&1
}

venv_python() {
    if [ -x .venv/Scripts/python.exe ]; then
        echo .venv/Scripts/python.exe
    else
        echo .venv/bin/python
    fi
}

if ! [ -x "$(venv_python)" ]; then
    python=()
    for candidate in python3.12 python3 python "py -3.12"; do
        read -r -a cmd <<<"$candidate"
        if is_312 "${cmd[@]}"; then
            python=("${cmd[@]}")
            break
        fi
    done
    if [ "${#python[@]}" -eq 0 ]; then
        echo "Erro: Python 3.12 não encontrado." >&2
        exit 1
    fi
    "${python[@]}" -m venv .venv
fi

vpy="$(venv_python)"
if ! is_312 "$vpy"; then
    echo "Erro: a .venv existente não usa Python 3.12. Apague a pasta .venv e rode de novo." >&2
    exit 1
fi

marker=.venv/.requirements-installed
if ! cmp -s requirements.txt "$marker"; then
    "$vpy" -m pip install --disable-pip-version-check -r requirements.txt
    cp requirements.txt "$marker"
fi

exec "$vpy" -m uvicorn app.main:app --host 127.0.0.1 --port "${PORT:-8000}"
