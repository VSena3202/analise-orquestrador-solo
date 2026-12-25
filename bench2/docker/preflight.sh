#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL
token="$("$BENCH_TOKEN_HELPER")"
export CLAUDE_CODE_OAUTH_TOKEN="$token"
test -n "$token"
docker run --rm --name bench2-preflight --user "$(id -u):$(id -g)" --memory 2500m --pids-limit 512 \
 --cap-drop ALL --security-opt no-new-privileges -e CLAUDE_CODE_OAUTH_TOKEN \
 -v "$work:/work" -v "$PWD/agents-c.json:/agents.json:ro" -w /work bench2-nim \
 timeout -k 30s 5m claude -p 'Teste de delegação. Use Agent uma vez com sonnet-dev e uma vez com haiku-dev, sem trocar os modelos. Peça a cada um apenas responder OK, sem ferramentas. Aguarde os dois e responda OK. Não acesse arquivos.' \
 --agents "$(cat agents-c.json)" --model claude-opus-5-6 --effort medium --output-format stream-json --verbose \
 --setting-sources project --strict-mcp-config --permission-mode acceptEdits --max-budget-usd 1 \
 --allowedTools Agent --disallowedTools WebSearch WebFetch </dev/null | python3 -c '
import json,sys,re
for line in sys.stdin:
 d=json.loads(line)
 if d.get("type")=="assistant":
  m=d["message"]
  print("model",m.get("model"),flush=True)
  for c in m["content"]:
   if c.get("name")=="Agent": print("agent",c["input"].get("subagent_type"),flush=True)
 if d.get("type")=="result":
  print(json.dumps({k:d.get(k) for k in ("subtype","is_error","total_cost_usd","modelUsage")}))
  if d.get("is_error"):print(re.findall("401|403|429|invalid model|not found|unauthorized|rate limit|timed out|authentication|credit balance|does not exist|not have access",str(d),re.I))
'
