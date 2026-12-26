#!/bin/sh
set -eu
exec python -m uvicorn app:app --port "$PORT"
