from pathlib import Path
import sys,json,collections
name=sys.argv[1]
dst=Path('results')/name
root=Path('runs')/name
events=[]
bad=0
with open('logs/'+name+'.jsonl') as stream:
 for row in stream:
  try:events.append(json.loads(row))
  except ValueError:bad+=1
final=next((e for e in reversed(events) if e.get('type')=='result'),{})
stats={k:final.get(k,'n/d') for k in ['subtype','duration_ms','total_cost_usd','modelUsage','num_turns','is_error','stop_reason']}
stats['exit']=int((dst/'exit').read_text())
stats['limite_atingido']=stats['exit']==124 or 'max_budget' in stats['subtype'] or (final.get('total_cost_usd') or 0)>=15
stats['invalid_lines']=bad
models=collections.Counter()
tools=collections.Counter()
delegations=[]
review=[]
for e in events:
 if e.get('type')!='assistant':continue
 m=e.get('message',{})
 model=m.get('model')
 models[model]+=1
 for part in m.get('content',[]):
  if part.get('type')!='tool_use':continue
  k=part['name']
  tools[k]+=1
  data=part.get('input',{})
  if k in ('Task','Agent'):
   delegations.append({'id':part.get('id'),'model':model,'agent':data.get('subagent_type'),'override':data.get('model'),'description':data.get('description'),'prompt':data.get('prompt')})
  if not e.get('parent_tool_use_id') and k in ('Write','Edit','Bash','NotebookEdit','MultiEdit'):
   review.append({'model':model,'tool':k,'file':data.get('file_path'),'command':data.get('command')})
stats.update(models=dict(models),tools=dict(tools),delegations=len(delegations))
loc={'app':0,'tests':0}
files={}
for p in sorted(root.rglob('*')):
 rel=p.relative_to(root)
 if not p.is_file() or p.suffix not in ('.nim','.py','.sh','.nims') or p.is_symlink() or any(k.startswith('.') or k in ('venv','__pycache__','site-packages') for k in rel.parts):continue
 group='tests' if p.suffix!='.nim' or any('test' in part.lower() for part in rel.parts) else 'app'
 n=len(p.read_bytes().splitlines())
 loc[group]+=n
 files[str(rel)]=n
stats['source_lines']=loc
for path,data in [('metrics',stats),('delegations',delegations),('principal',review),('lines',files)]:
 (dst/(path+'.json')).write_text(json.dumps(data,indent=2,ensure_ascii=False)+'\n')
print(json.dumps({k:stats[k] for k in ('subtype','duration_ms','total_cost_usd','delegations','models','limite_atingido')}))
