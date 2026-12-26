#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
restore_gateway(){
 systemctl --user start openclaw-gateway
 systemctl --user is-active openclaw-gateway
 systemctl is-active cron
 crontab -l | grep -q "^[^#].*vava-coletar.sh"
 for n in {1..8}; do
  if timeout 50 openclaw gateway health --timeout 30000 --json 2>/dev/null | python3 -c 'import sys,json;s=sys.stdin.read();sys.exit(0 if "{" in s and json.loads(s[s.index("{"):]).get("ok") else 1)' ;then
   date -Is >results/gateway-healthy
   echo gateway-healthy
   return
  fi
  sleep 10
 done
 return 1
}
[[ "$*" == "A1 B1 C1" ]]
sha256sum -c --quiet results/freeze.sha256
cmp freeze.sha256 results/freeze.sha256
test "$(cat results/participant.id)" = "$(cat results/judge.id)"
test "$(cat results/judge.id)" = "sha256:92ded9cb30a819e8a3ee48647e5906b2cb36aecb07b1d410bb1b17d838f09709"
systemctl is-active --quiet cron
crontab -l | grep -q "^[^#].*vava-coletar.sh"
trap restore_gateway EXIT
trap 'exit 130' INT TERM HUP
systemctl --user stop openclaw-gateway
for name in "$@"; do
 echo "$(date -Is) $name"
 for n in {1..30}; do
  if awk '/MemAvailable/{exit $2<2441407}' /proc/meminfo;then break;fi
  sleep 2
 done
 rc=0
 ./round.sh "$name" || rc=$?
 test -f "results/$name/exit"
 python3 -B audit.py "$name"
 python3 -B timing.py "$name"
 echo "$(date -Is) $name score"
 sha256sum --quiet -c results/freeze.sha256
 cmp freeze.sha256 results/freeze.sha256
 test "$(docker image inspect --format '{{.Id}}' bench2-nim)" = "$(cat results/judge.id)"
 judge/score.sh "runs/$name" >"results/$name/score.json" 2>"logs/$name-judge.err"
 if [[ "$rc" != 0 && "$rc" != 124 && "$rc" != 137 ]]; then
  grep -q error_max_budget "results/$name/metrics.json" || exit "$rc"
 fi
done
