"""Gera em stdout o script operacional. O contrato e o juiz continuam congelados."""
from pathlib import Path
script = Path("round.sh").read_text()
def replace(old, new):
    global script
    assert script.count(old)==1
    script=script.replace(old,new)

replace("[ABC]1$", "[ABC][23]$")
replace("if (x['utilization'] or 0)>=100",
        "if (x['utilization'] or 0)>=(40 if x is q['five_hour'] else 100)")
replace(' sleep "$delay"', '''
 unset CLAUDE_CODE_OAUTH_TOKEN token
 echo "Pausa de cota $delay s"
 restore_gateway
 sleep "$delay"
 systemctl --user stop openclaw-gateway
 sleep 4
 sha256sum --quiet -c results/freeze.sha256
 test "$(docker image inspect --format '{{.Id}}' bench2-nim)" = "$(cat results/participant.id)"
 systemctl is-active --quiet cron
 crontab -l | grep -q "^[^#].*vava-coletar.sh"
 awk '/MemAvailable/{exit $2<2441407}' /proc/meminfo''')
replace('python3 -B launch.py', 'python3 budget.py 15\npython3 -B launch.py')
print(script,end='')
