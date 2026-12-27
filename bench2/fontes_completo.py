"""Consolida evidência pública para o relatório longo sem tocar nos registros originais."""
from pathlib import Path
from statistics import median
import json
root=Path(__file__).resolve().parent
dest=root/'dados/completo'
def read(p):return json.loads(p.read_text())
def write(name, data):
    (dest/name).write_text(json.dumps(data,indent=2,ensure_ascii=False)+'\n')
first=root.parent/'bench/results'
prior={}
for f in sorted(first.glob('[AB]?/meta.json')):
    meta=read(f)
    prior[f.parent.name]={k:meta[k] for k in ('cost','seconds','budget','models')}
    prior[f.parent.name]['nota']=read(f.with_name('score.json'))['total']
write('benchmark1.json',prior)
allrows={}
for p in sorted((root/'dados/principal/results').glob('??/lines.json')):
    n=p.parent.name
    files=read(p)
    row=allrows[n]={}
    for kind in ('score','metrics','timing','delegations'):
        data=read(p.with_name(kind+'.json'))
        if kind=='score':
            row['nota']=data['score']
            row['acertos']=sum(v=='ok' for v in data['cases'].values())
            row['nativos']=len(data['cases'])
            row['pico']=data.get('peak_bytes')
            row['memoria']=data.get('memory_points')
            row['instrucoes_pontos']=sum(v['points'] for v in data['profiles']) if data['profiles'] else None
            row['Ir']=sum(v['Ir'] for v in data['profiles']) if data['profiles'] else None
        if kind=='metrics':
            row['usd']=data['total_cost_usd']
            row['turnos_ultimo']=data['num_turns']
            row['turnos']=0
            u=data['modelUsage']['claude-opus-5-6']
            row['cache_1h']=u['cacheCreationEphemeral1hInputTokens']
            estimate=(4*u['inputTokens']+20*u['outputTokens']+8*row['cache_1h']+0.2*u['cacheReadInputTokens'])/1e6
            assert abs(estimate-u['costUSD'])<1e-8
            row['usd_cache_hipotetico']=data['total_cost_usd']-3*row['cache_1h']/1e6
            row['delegacoes']=data['delegations']
        if kind=='timing':row['segundos']=data['elapsed_s']
        if kind=='delegations':row['tarefas']=[[x['agent'],x['description']] for x in data]
    row['nim']=sum(v for k,v in files.items() if k.endswith('.nim') and not k.startswith('tests/'))
    row['testes']=sum(v for k,v in files.items() if k.startswith('tests/'))
    row['build']=files.get('build.sh',0)
    row['interrompidas']=[]
    log=root/'dados/principal/logs'/(n+'.jsonl')
    for i,line in enumerate(log.read_text().splitlines(),1):
        e=json.loads(line)
        if e['type']=='result':
            row['turnos']+=e['num_turns']
        if e.get('subtype')=='init':
            row['ferramentas']=e['tools']
        if e['type']=='assistant' and 'contexto_inicial' not in row:
            u=e['message']['usage']
            row['contexto_inicial']=sum(u[k] for k in ('input_tokens','cache_creation_input_tokens','cache_read_input_tokens'))
        if e.get('subtype')=='task_notification' and e.get('status')=='stopped' and e.get('summary') in [d for _,d in row['tarefas']]:
            row['interrompidas'].append([i,e['summary']])
write('sessoes.json',allrows)
summary={}
for v in 'ABC':
    rows=[d for n,d in allrows.items() if n[0]==v]
    summary[v]={}
    for k in ('nota','usd','segundos','turnos','delegacoes','nim','testes'):
        values=[r[k] for r in rows]
        summary[v][k]=dict(min=min(values),mediana=median(values),max=max(values))
write('variantes.json',summary)
# Excertos reproduzíveis da especificação e do protocolo, distintos dos resultados.
files=['TASK.md','PREREGISTRO.md','judge/VALIDACAO.md','extra-A.txt','extra-B.txt',
       'extra-C.txt','agents-b.json','agents-c.json','../bench/results/RELATORIO.md']
write('documentos.json',{name:(root/name).read_text().splitlines() for name in files})

# Mantém a contabilidade posterior separada das sessões experimentais.
import csv
from decimal import Decimal
reviews=[]
for suffix in ('','-2'):
    f=root/'revisao'/('claude-critica'+suffix+'.json')
    response=json.loads(f.read_text(),parse_float=Decimal)
    md=f.with_name('CRITICA-CLAUDE'+suffix+'.md')
    assert md.read_bytes()==response['result'].encode('utf-8') and not response['is_error']
    reviews.append(dict(fonte=f.name,modelos=list(response['modelUsage']),
                        usd=str(response['total_cost_usd']),duracao_ms=response['duration_ms']))
with (root/'analise/orcamento.csv').open() as stream:
    prior_usd=sum(Decimal(r['usd']) for r in csv.DictReader(stream))
editorial=sum(Decimal(r['usd']) for r in reviews)
assert prior_usd+editorial<=150
write('revisoes.json',dict(pareceres=reviews,anterior_usd=str(prior_usd),
                           revisao_usd=str(editorial),total_usd=str(prior_usd+editorial),
                           teto_usd=150,versao_cli='2.1.353'))
