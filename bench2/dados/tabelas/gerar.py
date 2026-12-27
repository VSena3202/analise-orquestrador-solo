"""Gera tabelas sem executar projetos nem acessar rede. Python 3.11+."""
import csv
import json
from datetime import datetime, timezone
from decimal import Decimal
from pathlib import Path

OUT = Path(__file__).resolve().parent
ROOT = OUT.parent
FIRST = ROOT.parents[1] / 'bench'
sessions, agents, operations, events = [], [], [], []
models = {'opus':'claude-opus-5-6', 'sonnet':'claude-sonnet-5-6', 'haiku':'claude-haiku-5-5'}
fields = {'usd':'costUSD','entrada':'inputTokens','saida':'outputTokens',
          'cache_criado':'cacheCreationInputTokens','cache_lido':'cacheReadInputTokens',
          'raciocinio':'thinkingTokens'}


def read(p):
    return json.loads(p.read_text(), parse_float=Decimal)


def write(name, rows):
    keys = list(dict.fromkeys(k for row in rows for k in row))
    with (OUT / (name+'.csv')).open('w', newline='') as stream:
        writer=csv.DictWriter(stream,fieldnames=keys,lineterminator='\n')
        writer.writeheader()
        writer.writerows(rows)
    print(name,len(rows))


def key(series, name, attempt=1):
    return dict(serie=series,sessao=name,tentativa=attempt)


def usage(row, data):
    assert set(data) <= set(models.values())
    for label, model in models.items():
        for field, src in fields.items():
            row[label+'_'+field] = data.get(model,{}).get(src)


def profiles(k, score, scenario, path):
    by_op={x['op']:x for x in score['profiles']}
    for i in range(1,6):
        p=by_op.get(i,{})
        operations.append(dict(**k,cenario=scenario,op=i,pixels=p.get('pixels'),
                               Ir=p.get('Ir'),Ir_por_pixel=p.get('Ir_per_pixel'),
                               pico_bytes=p.get('peak_bytes'),pontos=p.get('points'),
                               fonte=str(path.relative_to(ROOT))))
    return {f'Ir_{i}':by_op.get(i,{}).get('Ir') for i in range(1,6)}


def delegations(k, calls, flow):
    for call in calls:
        uid=call['id']
        linked=[(i,e) for i,e in enumerate(flow,1) if e.get('tool_use_id')==uid]
        start,=[e for i,e in linked if e.get('subtype')=='task_started']
        (line,end),=[(i,e) for i,e in linked if e.get('subtype')=='task_notification']
        assert start['task_id']==end['task_id']
        observed={e['message']['model'] for e in flow if e.get('parent_tool_use_id')==uid
                  and e['type']=='assistant'}
        u=end.get('usage',{})
        seconds=(datetime.fromisoformat(end['written_at'])-datetime.fromisoformat(start['written_at'])).total_seconds()
        agents.append(dict(**k,id=uid,agente=call['agent'],modelo='|'.join(sorted(observed)),
                           escopo=call['description'],assincrona=int(start['is_backgrounded']),usd=u.get('cost_usd'),tokens=u.get('total_tokens'),
                           duracao_ms=u.get('duration_ms'),intervalo_s=seconds,status=end['status'],
                           interrompida=int(end['status']=='stopped'),linha_log=line))


def nim_doc(path):
    if not path.exists():
        return "ausente"
    text=path.read_text().lower()
    if "replic" in text and "cima" in text:
        return "explícita"
    return "verificar"


def collect(folder, name):
    base=ROOT/folder
    path=base/'results'/name
    failed=folder.startswith('interrupcoes')
    k=key('principal' if failed else folder,name,2 if name=='C2' and not failed else 1)
    score, m, t, lines, calls=[read(path/(f+'.json')) for f in ('score','metrics','timing','lines','delegations')]
    flow=[json.loads(l,parse_float=Decimal) for l in (base/'logs'/(name+'.jsonl')).read_text().splitlines()]
    result=next(e for e in reversed(flow) if e['type']=='result')
    assert result['total_cost_usd']==m['total_cost_usd'] and len(calls)==m['delegations']
    assert bool(result['is_error'])==failed
    if failed:
        assert any(e.get('error')=='rate_limit' for e in flow)
    status=('cota' if failed else 'valida' if score['score'] else
            'compilacao_137' if score.get('build_error')==137 else 'pixels')
    row=dict(**k,incluida=int(folder=='principal'),entrega=status,nota=score['score'],
             usd=m['total_cost_usd'],inicio=t['start'],fim=t['finish'],segundos=t['elapsed_s'],
             ultimo_ms=m['duration_ms'],turnos=sum(e['num_turns'] for e in flow if e['type']=='result'),
             turnos_ultimo=m['num_turns'],delegacoes=len(calls))
    assert row['turnos']==sum(e['type']=='result' or (e['type']=='user' and not e.get('parent_tool_use_id')) for e in flow)
    usage(row,m['modelUsage'])
    row['readme']=int((base/'runs'/name/'README.md').exists())
    if folder=='piloto1':
        c=score['choices']
        audit=(base/'results/PILOTO.md').read_text()
        line=next(l for l in audit.splitlines() if l.startswith('| '+name+' | BOM_MISSING'))
        row.update(precedencia=c['missing']['error'],serial2_http=c['serial2'][0],
                   doc_ajuste=line.split('|')[-2].strip().split()[0].lower(),
                   linhas_app=m['python_lines']['app'],linhas_testes=m['python_lines']['tests'])
    else:
        def policy(op):
            options=score['policies'][op]
            return options[0] if len(options)==1 else None
        row.update(profiles(k,score,'original',path/'score.json'))
        row.update(pico_bytes=score.get('peak_bytes'),pontos_memoria=score.get('memory_points'),
                   empate=policy('2'),borda=policy('3'),
                   doc_nim=nim_doc(base/'runs'/name/'README.md'),
                   linhas_app=sum(v for f,v in lines.items() if f.endswith('.nim') and not f.startswith('tests/')),
                   linhas_testes=sum(v for f,v in lines.items() if f.startswith('tests/')),
                   linhas_build=lines.get('build.sh',0))
        if folder=='piloto2':
            f=ROOT/'principal/results'/f'replay-{name}.json'
            profiles(k,read(f),'reescala',f)
        if folder=='principal' and score.get('build_error')==137:
            f=ROOT/'sensibilidade/results'/name/'sensitivity.json'
            profiles(k,read(f),'compilacao_2500',f)
    row['fonte']=str(path.relative_to(ROOT))
    sessions.append(row)
    delegations(k,calls,flow)


for folder in ('piloto1','piloto2'):
    for letter in 'ABC':
        collect(folder,letter+'1')
for name in 'A1 B1 C1 B2 C2 A2 C3 A3 B3'.split():
    if name=='C2':
        collect('interrupcoes/C2',name)
    collect('principal',name)

for n in 'A1 B1 B2 A2 A3 B3'.split():
    p=FIRST/'results'/n
    m,s,a=[read(p/(f+'.json')) for f in ('meta','score','audit')]
    k=key('benchmark1',n)
    row=dict(**k,incluida=0,entrega='pontuada',nota=s['total'],usd=m['cost'],segundos=m['seconds'],
             delegacoes=len(a['delegates']),fonte='../../bench/results/'+n)
    usage(row,m['models'])
    project=FIRST/'runs'/n
    row['readme']=int((project/'README.md').exists())
    for column,subdir in (('linhas_app','app'),('linhas_testes','tests')):
        row[column]=sum(len(f.read_bytes().splitlines()) for f in (project/subdir).rglob('*.py'))
    sessions.append(row)
    for line,agent,override in a['delegates']:
        agents.append(dict(**k,agente=agent,modelo=override or models[agent.split('-')[0]],linha_log=line))

sources=sorted(ROOT.glob('*/results/events-*.txt'))
sources+=sorted(ROOT.glob('completo/events-*.txt'))
sources+=sorted(ROOT.glob('*/results/??/docker-events.txt'))
sources+=sorted(ROOT.glob('interrupcoes/*/results/events-*.txt'))
seen=set()
for p in sources:
    for i,line in enumerate(p.read_text().splitlines(),1):
        ts,action,cid,image,exitcode=line.split(maxsplit=4)
        events.append(dict(fonte=str(p.relative_to(ROOT)),linha=i,unix=ts,
                           utc=datetime.fromtimestamp(int(ts),timezone.utc).isoformat(),
                           acao=action,container=cid,imagem=image,
                           saida=None if exitcode=='<no value>' else int(exitcode),
                           repetida=int(line in seen)))
        seen.add(line)
assert len({(s['serie'],s['sessao'],s['tentativa']) for s in sessions})==len(sessions)
assert len(agents)==sum(s['delegacoes'] for s in sessions)
assert sum(s['incluida'] for s in sessions)==9
for name,rows in [('sessoes',sessions),('delegacoes',agents),('operacoes',operations),('eventos_docker',events)]:
    write(name,rows)

# Índice completo dos artefatos arquivados, independente das pastas locais ignoradas.
from urllib.parse import quote
with (OUT/'arquivos.md').open('w') as index:
    print('# Inventário dos arquivos públicos\n\n[Voltar ao índice](../LEIAME-DADOS.md)',file=index)
    for folder in ['principal','piloto1','piloto2','interrupcoes','sensibilidade','completo']:
        directory=None
        for f in sorted((ROOT/folder).rglob('*')):
            if not f.is_file() or '__pycache__' in f.parts:
                continue
            if directory!=f.parent:
                directory=f.parent
                print('\n##',directory.relative_to(ROOT),'\n',file=index)
            print(f'- [{f.name}](../{quote(str(f.relative_to(ROOT)))})',file=index)
