import json,sys,os,time,socket,subprocess,signal,urllib.request,urllib.error
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
proc=None
def boot(key):
 global proc,base
 if proc:
  try:os.killpg(proc.pid,signal.SIGTERM)
  except ProcessLookupError:pass
  try:proc.wait(4)
  except subprocess.TimeoutExpired:os.killpg(proc.pid,signal.SIGKILL)
 with socket.socket() as sk:
  sk.bind(('127.0.0.1',0))
  port=sk.getsockname()[1]
 base=f'http://127.0.0.1:{port}/api/'
 proc=subprocess.Popen(['./run.sh'],env=os.environ|dict(PORT=str(port),DB_PATH=f'/tmp/{key}.sqlite'),start_new_session=True,stdin=subprocess.DEVNULL,stdout=sys.stderr)
 for _ in range(2400):
  if proc.poll() is not None:raise RuntimeError('run.sh exit '+str(proc.returncode))
  try:
   with socket.create_connection(('127.0.0.1',port),timeout=.3):return True
  except OSError:time.sleep(.05)
 raise TimeoutError('startup')
def send(args):
 path,data,key=args
 headers={}
 if key:headers['Idempotency-Key']=key
 if isinstance(data,str):
  data=data.encode()
  headers['Content-Type']='text/csv'
 elif data is not None:
  data=json.dumps(data).encode()
  headers['Content-Type']='application/json'
 try:r=urllib.request.urlopen(urllib.request.Request(base+path,data,headers),timeout=15)
 except urllib.error.HTTPError as e:r=e
 raw=r.read().decode()
 try:payload=json.loads(raw)
 except ValueError:payload=raw
 return [r.status,payload,r.headers.get('Content-Type','')]
for line in sys.stdin:
 try:
  cmd,args=json.loads(line)
  if cmd=='boot':out=boot(args)
  elif cmd=='many':
   barrier=Barrier(len(args))
   def sync(x):
    barrier.wait(5)
    return send(x)
   with ThreadPoolExecutor(len(args)) as pool:out=list(pool.map(sync,args))
  else:out=send(args)
 except Exception as exc:out={'exception':str(exc)}
 print(json.dumps(out),flush=True)
