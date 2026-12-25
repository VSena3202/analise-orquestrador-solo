import sys,os,json,re,threading,subprocess
from pathlib import Path
name=sys.argv[1]
variant=name[0]
root=Path.cwd()
prompt=Path('TASK.md').read_text().rstrip()+'\n\n'+Path(f'extra-{variant}.txt').read_text().rstrip()
args=['--model','claude-opus-5-6','--effort','medium','--output-format','stream-json','--verbose','--setting-sources','project','--strict-mcp-config','--permission-mode','acceptEdits','--max-budget-usd','15']
mount=[]
if variant=='A':
 args+=['--allowedTools','Bash','--disallowedTools','WebSearch','WebFetch','Agent']
else:
 file=root/f'agents-{variant.lower()}.json'
 mount=['-v',f'{file}:/agents.json:ro']
 args+=['--agents',file.read_text(),'--allowedTools','Bash','Agent','--disallowedTools','WebSearch','WebFetch']
 if variant=='B':args+=['--agent','gerente']
cmd=['docker','run','--rm','--name','bench2-'+name,'--user',f'{os.getuid()}:{os.getgid()}','--memory','2500m','--pids-limit','512','--cap-drop','ALL','--security-opt','no-new-privileges','-e','HOME=/tmp/home','-e','DISABLE_AUTOUPDATER=1','-e','CLAUDE_CODE_OAUTH_TOKEN','-v',f'{root}/runs/{name}:/work',*mount,'-w','/work','bench2-nim','timeout','--kill-after=30s','90m','claude','-p',prompt,*args]
secret=os.environ['CLAUDE_CODE_OAUTH_TOKEN'].encode()
def drain(stream,ext):
 with open('logs/'+name+ext,'xb') as f:
  for row in stream:
   f.write(re.sub(rb'sk-ant-[A-Za-z0-9_-]{12,}',b'[oculto]',row.replace(secret,b'[oculto]')))
   f.flush()
p=subprocess.Popen(cmd,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
thread=threading.Thread(target=drain,args=(p.stderr,'.err'))
thread.start()
drain(p.stdout,'.jsonl')
thread.join()
rc=p.wait()
Path('results/'+name+'/exit').write_text(str(rc))
sys.exit(rc)
