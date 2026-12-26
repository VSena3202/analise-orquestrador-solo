#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
unset ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_API_KEY
name="${1:?}"
[[ "$name" =~ ^[ABC]1$ ]]
cmp freeze.sha256 results/freeze.sha256
sha256sum --quiet -c results/freeze.sha256
[[ "$(docker image inspect --format '{{.Id}}' bench2-nim)" == "$(cat results/participant.id)" ]]
systemctl is-active --quiet cron
crontab -l | grep -q "^[^#].*vava-coletar.sh"
awk '/MemAvailable/{exit $2<2441407}' /proc/meminfo
test "$(df --output=avail -k . | tail -1)" -ge 10485760
work="$PWD/runs/$name"
mkdir -p "$work" "results/$name"
test -z "$(ls -A "$work")"
test ! -e "logs/$name.jsonl"
while true; do
 if ! token="$("$BENCH_TOKEN_HELPER" 2> >(python3 -c 'import sys;data=sys.stdin.read().lower();print("expirando" if "expir" in data else ("erro" if data else "ok"))' >"results/$name/token-status"))"; then
  test -s "results/$name/token-status" || sleep 1
  grep -q expirando "results/$name/token-status"
  unset CLAUDE_CODE_OAUTH_TOKEN
  claude -p ok --model claude-haiku-5-5 --output-format json | python3 -c 'import sys,json;d=json.load(sys.stdin);print(json.dumps({k:d.get(k) for k in ("total_cost_usd","modelUsage","is_error")}))' >>results/renovacoes.jsonl
 fi
 export CLAUDE_CODE_OAUTH_TOKEN="$("$BENCH_TOKEN_HELPER" 2>/dev/null)"
 test -n "$CLAUDE_CODE_OAUTH_TOKEN"
 python3 quota.py >"results/$name/quota.json"
 delay=$(python3 - "results/$name/quota.json" <<'PY'
import json,sys,time,datetime
q=json.load(open(sys.argv[1]))
assert 'five_hour' in q
print(max([0]+[int(datetime.datetime.fromisoformat(x['resets_at']).timestamp()-time.time())+60 for x in q.values() if (x['utilization'] or 0)>=100]))
PY
)
 if ((delay<=0));then break;fi
 sleep "$delay"
done
python3 -B launch.py "$name"
