import pathlib,os,subprocess as sp,sys,json,hashlib,re,time,datetime,threading
P=pathlib.Path
root=P(__file__).resolve().parents[1]
b=root/'bench'
r=b/'results'
logs=b/'logs'
env=dict(os.environ,DISABLE_AUTOUPDATER='1',PYTHONUTF8='1',PYTHONIOENCODING='utf-8')
for key in ('ANTHROPIC_BASE_URL','ANTHROPIC_AUTH_TOKEN'):env.pop(key,None)
env['PATH']=str(root/'.venv/Scripts')+';'+str(P.home()/'.local/bin')+r';C:\Program Files\Git\bin;'+env['PATH']
cli=str(P.home()/'.local/bin/claude.exe')
secret=env.pop('DEEPSEEK_API_KEY')
def quota():
 q=sp.run([cli,'-p','/usage','--model','claude-opus-5-6','--tools','','--strict-mcp-config','--setting-sources','project','--no-session-persistence'],env=env,cwd=b,stdin=sp.DEVNULL,capture_output=True,encoding='utf8',timeout=60)
 lines=[s for s in q.stdout.splitlines() if '% used' in s]
 print(lines,flush=True)
 vals=[100-int(re.search(r'(\d+)% used',s)[1]) for s in lines]
 return lines,vals
def check():
 files=(r/'judge.sha256').read_text().splitlines()
 assert set(p.as_posix() for p in (b/'judge').rglob('*') if p.is_file())==set((root/x.split('  ')[1]).as_posix() for x in files)
 for line in files:
  digest,path=line.split('  ')
  assert hashlib.sha256((root/path).read_bytes()).hexdigest()==digest
def clean(src,dst):
 with dst.open('wb') as f:
  for line in src:
   if secret.encode() in line:
    (r/'alert.txt').write_text('Segredo detectado e removido de '+dst.name)
   f.write(line.replace(secret.encode(),b'[REDACTED]'))
   f.flush()
def stamp():return datetime.datetime.now().astimezone().isoformat()
def save(path,data):path.write_text(json.dumps(data,indent=2,ensure_ascii=False),encoding='utf8')
def run(name):
 check()
 variant=name[0]
 work=b/'runs'/name
 assert not any(work.iterdir()) and not (logs/(name+'.jsonl')).exists()
 state=r/name
 state.mkdir(exist_ok=True)
 prior=[json.loads(p.read_text(encoding='utf8')) for p in r.glob('??/meta.json')]
 used=sum(a['cost'] for a in prior if a.get('cost')!=None)+0.03445499
 assert all(a.get('cost')!=None for a in prior)
 lines,vals=quota()
 similar=[a for a in prior if a['name'][0]==variant and a.get('spent')]
 threshold=[max([v]+[a['spent'][i]+2 for a in similar if len(a['spent'])>i]) for i,v in enumerate([20,5]+[5]*max(0,len(vals)-2))]
 ok=len(vals)>=2 and all(a>=t for a,t in zip(vals,threshold))
 info=dict(name=name,start=stamp(),quota=lines,available=vals,minimum=threshold,proceed=ok,reason='Previsão incerta. Reserva inicial de 20 pontos de sessão e 5 semanais para até 60 min e US$ 10. Considera o maior consumo da variante mais 2 pontos se superior.' if not similar else 'Reserva inicial ou maior consumo observado na variante mais 2 pontos, o maior dos dois.')
 save(state/'quota.json',info)
 if not ok:sys.exit('Cota a revisar')
 budget=min(10, int((60-used)*100)/100)
 assert budget>0
 task=(b/'TASK.md').read_text(encoding='utf8').rstrip()+'\n\n'
 md=(root/'agent.md').read_text(encoding='utf8')
 extra=md.split('$(cat "$BENCH/TASK.md")\n\n')[1 if variant=='A' else 2].split('" \\')[0]
 args=[cli,'-p',task+extra,'--model','claude-opus-5-6','--effort','medium']
 if variant=='A':args+=['--allowedTools','Bash','--disallowedTools','Agent']
 else:args+=['--agents',str(b/'agents.json'),'--agent','gerente','--allowedTools','Bash','Agent']
 args+=['--output-format','stream-json','--verbose','--setting-sources','project','--strict-mcp-config','--permission-mode','acceptEdits','--max-budget-usd',str(budget)]
 e=env|dict(LLM_API_KEY=secret,LLM_BASE_URL='https://api.deepseek.com',LLM_MODEL='deepseek-flash')
 start=time.monotonic()
 p=sp.Popen(args,env=e,cwd=work,stdin=sp.DEVNULL,stdout=sp.PIPE,stderr=sp.PIPE)
 print(name,'started',p.pid,flush=True)
 threads=[threading.Thread(target=clean,args=(stream,logs/(name+ext))) for stream,ext in [(p.stdout,'.jsonl'),(p.stderr,'.err')]]
 for t in threads:t.start()
 limit=False
 try:p.wait(3600)
 except sp.TimeoutExpired:
  sp.run(['taskkill','/T','/F','/PID',str(p.pid)],capture_output=True)
  limit=True
 for t in threads:t.join(10)
 duration=time.monotonic()-start
 events=[json.loads(x) for x in (logs/(name+'.jsonl')).read_text(encoding='utf8').splitlines() if x.startswith('{')]
 end=next((x for x in reversed(events) if x.get('type')=='result'),{})
 cost=end.get('total_cost_usd')
 info.update(seconds=duration,finish=stamp(),budget=budget,cost=cost,exit=p.returncode,subtype=end.get('subtype'),limit=limit or 'budget' in str(end.get('subtype')) or (cost or 0)>=budget,models=end.get('modelUsage'),usage=end.get('usage'))
 save(state/'meta.json',info)
 print(name,duration,cost,p.returncode,info['subtype'],flush=True)
 try:
  after,av=quota()
  info.update(after=after,spent=[max(0,a-z) for a,z in zip(vals,av)])
  save(state/'meta.json',info)
 except Exception:pass
 if not info['limit'] and p.returncode and not any(work.iterdir()):sys.exit('Verificar infraestrutura')
 check()
 sp.run([r'C:\Program Files\Git\bin\bash.exe',str(b/'judge/score.sh'),str(work)],check=True)
if __name__=='__main__':run(sys.argv[1])
