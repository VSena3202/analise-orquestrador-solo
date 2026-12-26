#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
case "$*" in
 "B2 C2 A2") block=2 ;;
 "C2 A2") test -s results/B2/score.json && test -s interrupcoes/C2/results/C2/metrics.json || exit 2; block=2 ;;
 "C3 A3 B3") block=3 ;;
 *) exit 2 ;;
esac
git show benchmark-2-piloto3-nim:bench2/freeze.sha256 | cmp - freeze.sha256
sha256sum --quiet -c freeze.sha256
python3 budget.py 15
for name in "$@"; do test ! -e "logs/$name.jsonl"; done
# Use the frozen scripts in memory. Extend only the round identifiers and
# order, add a cumulative budget guard and retain Docker event metadata.
run_round() (
 python3 budget.py 15 || exit 1
 # Require headroom for a full session. Restore service while waiting.
 script=$(python3 round_script.py) || exit 1
 bash -c "$script" ./round.sh "$1"
)
record_events(){
 docker events --since "$start" --until "$(date +%s)" --filter type=container --filter image=bench2-nim \
   --format '{{.Time}} {{.Action}} {{.Actor.ID}} {{.Actor.Attributes.image}} {{.Actor.Attributes.exitCode}}' >"results/events-$block.txt"
}
start=$(date +%s)
cp results/gateway-healthy "results/gateway-before-$block"
source /dev/stdin "$@" < <(sed -e '/^\[\[ "\$\*" == "A1 B1 C1" \]\]/d' \
 -e '/^trap restore_gateway EXIT/i export -f restore_gateway' \
 -e 's|^ ./round.sh | run_round |' -e '/^ head -2/d' -e '/^done$/a record_events' pilot.sh)
