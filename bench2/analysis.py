"""Reproduz os resultados a partir das cópias públicas, sem rede ou Claude."""
import csv,json,statistics as st
from decimal import Decimal as D
from pathlib import Path
from itertools import combinations
root=Path(__file__).resolve().parent
base=root/'dados'/'principal'/'results'
dest=root/'analise'
dest.mkdir(exist_ok=True)
def read(path):return json.loads(path.read_text(),parse_float=D)
def write(name,rows):
    with (dest/(name+'.csv')).open('w',newline='') as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]),lineterminator='\n')
        w.writeheader()
        w.writerows(rows)
def stats(x):return dict(mediana=st.median(x),minimo=min(x),maximo=max(x))
data={}
profiles=[]
models=[]
for n in 'A1 B1 C1 B2 C2 A2 C3 A3 B3'.split():
    def get(k):return read(base/n/(k+'.json'))
    score=get('score')
    m=get('metrics')
    timing=get('timing')
    valid=score['score']>0
    assert not valid or (len(score['cases'])==42 and set(score['cases'].values())=={'ok'} and len(score['profiles'])==5)
    data[n]=dict(sessao=n,nota=score['score'],valida=int(valid),usd=m['total_cost_usd'],
                 segundos=timing['elapsed_s'],delegacoes=m['delegations'],turnos=sum(
                     e['num_turns'] for e in map(json.loads,(base.parent/'logs'/(n+'.jsonl')).read_text().splitlines())
                     if e['type']=='result'),
                 pico_bytes=score.get('peak_bytes'),memoria=score.get('memory_points'),
                 Ir=sum(p['Ir'] for p in score['profiles']) if valid else None,
                 empate='/'.join(score['policies']['2']) if len(score['policies']['2'])==1 else None,
                 borda='/'.join(score['policies']['3']) if len(score['policies']['3'])==1 else None)
    profiles.extend(dict(sessao=n,**p) for p in score['profiles'])
    for model,u in m['modelUsage'].items():
        models.append(dict(sessao=n,modelo=model,**{k:u.get(k) for k in ('inputTokens','outputTokens','cacheCreationInputTokens','cacheReadInputTokens','costUSD')}))
write('sessoes',list(data.values()))
write('perfis',profiles)
write('modelos',models)
summary=[]
pairs=[]
costs=[]
for v in 'ABC':
    rows=[data[v+b] for b in '123']
    dollars=sum(r['usd'] for r in rows)
    points=sum(r['nota'] for r in rows)
    count=sum(r['valida'] for r in rows)
    costs.append(dict(variante=v,usd=dollars,validas=count,pontos=points,
                      usd_por_ponto=dollars/points if points else None,
                      usd_por_valida=dollars/count if count else None))
    for key in ('nota','usd','segundos','delegacoes','turnos'):
        summary.append(dict(variante=v,metrica=key,**stats([r[key] for r in rows])))
for a,b in combinations('ABC',2):
    for key in ('nota','usd','segundos','delegacoes'):
        x,y=([data[v+i][key] for i in '123'] for v in (a,b))
        pairs.append(dict(par=a+'-'+b,metrica=key,diferenca_medianas=st.median(x)-st.median(y),
                          **{'bloco'+str(i+1):p-q for i,(p,q) in enumerate(zip(x,y))}))
write('resumo',summary)
write('pares',pairs)
write('exploratorio-custos',costs)
# Auditoria independente dos agregados e da origem de cada observação.
for n,row in data.items():
    events=[json.loads(line,parse_float=D) for line in (base.parent/'logs'/(n+'.jsonl')).read_text().splitlines()]
    results=[e for e in events if e['type']=='result']
    assert row['turnos']==len(results)+sum(e['type']=='user' and not e.get('parent_tool_use_id') for e in events)
    assert results[-1]['total_cost_usd']==row['usd'] and not results[-1]['is_error']
    assert len(read(base/n/'delegations.json'))==row['delegacoes']
    if row['valida']:
        terms=[D(16)/(1+(D(p['Ir'])/p['pixels']/k)**2) for p,k in zip(read(base/n/'score.json')['profiles'],map(D,'2.3422 2.8577 1.9778 5.5827 3.0324'.split()))]
        assert round(sum(terms)+D(20)/(1+(D(row['pico_bytes'])/3276800)**4),4)==row['nota']
expenses=[]
for group in ('piloto1','piloto2','principal','interrupcoes/C2'):
    source=root/'dados'/group/'results'
    for f in sorted(source.glob('*/metrics.json')):
        expenses.append(dict(serie=group,item=f.parent.name,usd=read(f)['total_cost_usd']))
    if (source/'preflight.txt').exists():
        pre=json.loads((source/'preflight.txt').read_text().splitlines()[-1],parse_float=D)
        expenses.append(dict(serie=group,item='preflight',usd=pre['total_cost_usd']))
write('orcamento',expenses)
print('Gasto acumulado em USD',sum(x['usd'] for x in expenses))
# Os controles abaixo nunca entram nos agregados primários.
checks=[]
for n in ('B1','B3'):
    alt=read(root/'dados'/'sensibilidade'/'results'/n/'sensitivity.json')
    assert read(base/n/'score.json')['build_error']==137
    checks.append(dict(sessao=n,nota_primaria=data[n]['nota'],nota_exploratoria=alt['score'],
                       acertos_nativos=sum(v=='ok' for v in alt['cases'].values()),
                       perfis=len(alt['profiles']),compilacao_MiB=2500))
write('exploratorio-compilacao',checks)
