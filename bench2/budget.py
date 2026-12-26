"""Soma acumulada do último result de cada sessão, pré-testes e renovações."""
from decimal import Decimal
import json, sys
from pathlib import Path

def cost(line):
    return Decimal(str(json.loads(line,parse_float=Decimal)['total_cost_usd']))

total=Decimal(0)
for d in map(Path,('results-piloto1','results-piloto2','results')):
    subtotal=cost((d/'preflight.txt').read_text().splitlines()[-1])
    for f in sorted(d.glob('*/metrics.json')):
        subtotal+=cost(f.read_text())
    for f in d.glob('renovacoes.jsonl'):
        subtotal+=sum(cost(line) for line in f.read_text().splitlines())
    print(d,subtotal)
    total+=subtotal
for f in sorted(Path("interrupcoes").glob("*/results/*/metrics.json")):
    amount=cost(f.read_text())
    print(f, amount)
    total+=amount
print('USD',total,'saldo',150-total)
if total+Decimal(sys.argv[1] if len(sys.argv)>1 else '0')>150:
    sys.exit('Orçamento insuficiente')
