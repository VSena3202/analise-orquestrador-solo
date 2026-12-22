#!/bin/bash
exec python -m uvicorn app:app --port "$PORT"
