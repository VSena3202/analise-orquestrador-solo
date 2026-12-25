#!/usr/bin/env bash
set -euo pipefail
context=$(mktemp -d)
trap 'rm -rf "$context"' EXIT
cp "$(dirname "$0")/Dockerfile" "$context/"
cp -L "$HOME/.local/share/claude/versions/2.1.353" "$context/claude"
echo "6c8bbf41f69362e84ab62bfc261cd6d191de8c8c004fe4c4a93774e4c08df399  $context/claude" | sha256sum -c -
if ! docker image inspect bench2-participant >/dev/null 2>&1; then
  docker build -t bench2-participant "$context"
fi
docker build -t bench2-nim - < "$(dirname "$0")/Nim.Dockerfile"
