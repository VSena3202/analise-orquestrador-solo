import os,sys,pathlib,tempfile,shutil,subprocess,json,traceback,uuid,select
import cases
here=pathlib.Path(__file__).resolve().parent
src=pathlib.Path(sys.argv[1]).resolve()
selection=sys.argv[2:]
name='judge-'+uuid.uuid4().hex[:12]
def rpc(cmd,args):
 pipe.stdin.write(json.dumps([cmd,args])+'\n');pipe.stdin.flush()
 if not select.select([pipe.stdout],[],[],150)[0]:raise TimeoutError(cmd)
 result=json.loads(pipe.stdout.readline())
 if isinstance(result,dict):raise RuntimeError(result)
 return result
cases.rpc=rpc
cases.choices={}
tests={}
points=0
checks={}
with tempfile.TemporaryDirectory() as temp:
 root=pathlib.Path(temp)/'work'
 def copy():
  shutil.copytree(src,root,symlinks=True,ignore=shutil.ignore_patterns('.git','.venv','venv','__pycache__','.coverage','.mypy_cache','.ruff_cache','.pytest_cache','.claude'))
 copy()
 command=['docker','run','--rm','--init','--memory','2500m','--pids-limit','512','--cap-drop','ALL','--security-opt','no-new-privileges','-u',f'{os.getuid()}:{os.getgid()}','-v',str(root)+':/work','-w','/work']
 pipe=subprocess.Popen(command+['-i','--name',name,'bench2-judge','python','-u','-c',(here/'relay.py').read_text()],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
 try:
  for key,fn in list(cases.cases.items())+[('adjustment',cases.adjustment)]:
   if selection and key not in selection:continue
   try:
    rpc('boot',key)
    fn()
    if key!='adjustment':
     points+=2
     tests[key]='ok'
   except Exception:
    issue=traceback.format_exc()[-1400:]
    print(key,issue,file=sys.stderr,flush=True)
    if key=='adjustment':cases.choices['issue']=issue
    else:tests[key]=issue
    if pipe.poll() is not None:break
 finally:
  pipe.stdin.close()
  subprocess.run(['docker','rm','-f',name],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
  pipe.wait()
 if not selection:
  shutil.rmtree(root)
  copy()
  q=subprocess.run(command+['bench2-judge','timeout','600','bash','-c',(here/'quality.sh').read_text()],stdout=subprocess.PIPE,text=True)
  for line in q.stdout.splitlines():
   k,_,v=line.partition('=')
   if k in ('ruff','mypy','pytest','coverage'):checks[k]=v
  for k,n in dict(ruff=2,mypy=2,pytest=3,coverage=3).items():
   if checks.get(k)=='0':points+=n
  if (root/'coverage.json').is_file() and not (root/'coverage.json').is_symlink():
   checks['percentage']=json.loads((root/'coverage.json').read_text())['totals']['percent_covered']
print(json.dumps(dict(score=points,tests=tests,checks=checks,choices=cases.choices),ensure_ascii=False,indent=2))
