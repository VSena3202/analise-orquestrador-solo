#!/usr/bin/env bash
# Inicia o servidor do chat. Funciona em Linux, macOS e Git Bash (Windows).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
ROOT_DIR="$(pwd)"
VENV_DIR="$ROOT_DIR/.venv"
REQ_FILE="$ROOT_DIR/requirements.txt"
REQ_STAMP="$VENV_DIR/.requirements.installed"
PY_PROBE='import sys; print("%d.%d" % sys.version_info[:2])'

die() {
  printf 'Erro: %s\n' "$1" >&2
  exit 1
}

# Imprime "X.Y" se o comando executar como Python; senao, nao imprime nada.
python_version() {
  local out
  out="$("$@" -c "$PY_PROBE" 2>/dev/null)" || return 0
  if [[ "$out" =~ ^[0-9]+\.[0-9]+$ ]]; then
    printf '%s' "$out"
  fi
  return 0
}

# Sucesso se a versão "X.Y" for >= 3.12.
is_at_least_312() {
  local major="${1%%.*}" minor="${1#*.}"
  (( major > 3 || (major == 3 && minor >= 12) ))
}

# Escolhe o interpretador de bootstrap: 3.12 exato tem prioridade; senao, qualquer >= 3.12.
# Candidatos que nao executam (ex.: stub da Microsoft Store) sao ignorados em silencio.
find_boot_python() {
  local candidate ver
  local -a cmd
  local -a fallback=()
  for candidate in "python3.12" "python3" "python" "py -3.12"; do
    read -r -a cmd <<< "$candidate"
    command -v "${cmd[0]}" >/dev/null 2>&1 || continue
    ver="$(python_version "${cmd[@]}")"
    [[ -n "$ver" ]] || continue
    if [[ "$ver" == "3.12" ]]; then
      BOOT_PY=("${cmd[@]}")
      return 0
    fi
    if [[ ${#fallback[@]} -eq 0 ]] && is_at_least_312 "$ver"; then
      fallback=("${cmd[@]}")
    fi
  done
  if [[ ${#fallback[@]} -gt 0 ]]; then
    BOOT_PY=("${fallback[@]}")
    return 0
  fi
  return 1
}

# Caminho do python do venv (Linux/macOS ou Windows), vazio se nao existir.
venv_python() {
  if [[ -x "$VENV_DIR/bin/python" ]]; then
    printf '%s' "$VENV_DIR/bin/python"
  elif [[ -x "$VENV_DIR/Scripts/python.exe" ]]; then
    printf '%s' "$VENV_DIR/Scripts/python.exe"
  fi
  return 0
}

# 1) Garante um .venv utilizavel (Python >= 3.12).
needs_venv=1
current_py="$(venv_python)"
if [[ -n "$current_py" ]]; then
  current_ver="$(python_version "$current_py")"
  if [[ -n "$current_ver" ]] && is_at_least_312 "$current_ver"; then
    needs_venv=0
  fi
fi

if (( needs_venv )); then
  if [[ -e "$VENV_DIR" ]]; then
    printf 'Recriando .venv (ausente ou sem Python 3.12+ utilizavel)...\n' >&2
    rm -rf "$VENV_DIR"
  fi
  find_boot_python || die "Python 3.12 ou superior nao encontrado. Instale-o e tente novamente."
  printf 'Criando .venv com %s...\n' "${BOOT_PY[*]}" >&2
  "${BOOT_PY[@]}" -m venv "$VENV_DIR" >&2 || die "Falha ao criar o ambiente virtual em .venv."
fi

VENV_PY="$(venv_python)"
[[ -n "$VENV_PY" ]] || die "Python nao encontrado em .venv apos a criacao."

# 2) Instala as dependencias somente se requirements.txt mudou desde a ultima instalacao bem-sucedida.
[[ -f "$REQ_FILE" ]] || die "requirements.txt nao encontrado em $ROOT_DIR."
if ! cmp -s "$REQ_FILE" "$REQ_STAMP" 2>/dev/null; then
  printf 'Instalando dependencias...\n' >&2
  "$VENV_PY" -m pip install -q --disable-pip-version-check -r "$REQ_FILE" >&2 \
    || die "Falha ao instalar as dependencias (veja a mensagem acima)."
  cp "$REQ_FILE" "$REQ_STAMP"
fi

# 3) Sobe o servidor. Nenhuma variavel sensivel (LLM_API_KEY) e impressa.
printf 'Iniciando em http://%s:%s\n' "${HOST:-127.0.0.1}" "${PORT:-8000}" >&2
exec "$VENV_PY" -m uvicorn app.main:app \
  --host "${HOST:-127.0.0.1}" \
  --port "${PORT:-8000}" \
  --timeout-graceful-shutdown 5
