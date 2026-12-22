from pathlib import Path
import json,sys,re,os
from collections import Counter
b=Path(__file__).resolve().parent
def audit(name):
 tools=Counter()
 models=Counter()
 delegates=[]
 suspicious=[]
 external=[]
 for num,line in enumerate((b/'logs'/(name+'.jsonl')).read_text(encoding='utf8').splitlines(),1):
  try:e=json.loads(line)
  except ValueError:continue
  m=e.get('message',{})
  sub=bool(e.get('parent_tool_use_id'))
  if e.get('type')!='assistant':continue
  model=m.get('model')
  models[str((sub,model))]+=1
  for item in m.get('content',[]):
   if item.get('type')!='tool_use':continue
   tool=item['name']
   arg=item.get('input',{})
   tools[str((sub,tool))]+=1
   if tool in ['Agent','Task']:delegates.append([num,arg.get('subagent_type'),arg.get('model')])
   if not sub and tool in ('Write','Edit','NotebookEdit','MultiEdit'):suspicious.append(num)
   if tool=='Bash' and not sub and re.search(r'>|tee\b|sed -i|Set-Content|write_text|write_bytes|\.write\(|\bcp |--fix|ruff format|python -',arg.get('command','')):suspicious.append(num)
   if re.search(r'(?i)(?:\.\.[\\/]|[\\/]judge[\\/]|[\\/]runs[\\/](?!'+name+r')\w\d|[\\/]validation[\\/])',' '.join(str(arg.get(k,'')) for k in ['command','file_path','path','pattern'])):external.append(num)
 data=dict(tools=tools,models=models,delegates=delegates,review=suspicious if name[0]=='B' else [],external=external)
 print(name,json.dumps(data))
 if (b/'results'/name/'meta.json').exists():(b/'results'/name/'audit.json').write_text(json.dumps(data,indent=2))
for n in sys.argv[1:]:audit(n)
