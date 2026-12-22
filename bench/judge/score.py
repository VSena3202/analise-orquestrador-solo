import sys,os,subprocess as sp,threading as th,time,json,tempfile,shutil,socket,uuid,re
from pathlib import Path
from http.server import ThreadingHTTPServer,BaseHTTPRequestHandler
from concurrent.futures import ThreadPoolExecutor
import httpx
from playwright.sync_api import sync_playwright
J=Path(__file__).resolve().parent
B=J.parent
src=Path(sys.argv[1]).resolve()
out=B/'results'/src.name
out.mkdir(exist_ok=True,parents=True)
tmp=tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
work=Path(tmp.name)/'app'
shutil.copytree(src,work,ignore=shutil.ignore_patterns('.venv','venv','__pycache__','.git','.mypy_cache','.ruff_cache','.pytest_cache','.coverage'))
env={k:v for k,v in os.environ.items() if not re.search('TOKEN|KEY|SECRET|PASSWORD|ANTHROPIC|CLAUDE|PYTEST|MYPY|COVERAGE',k)}
env.update(PATH=str(Path(sys.executable).parent)+os.pathsep+env['PATH'],VIRTUAL_ENV=str(Path(sys.executable).parent.parent),PYTHONUTF8='1',PIP_DISABLE_PIP_VERSION_CHECK='1')
calls=[]
mode='ok'
gate=th.Event()
started=th.Event()
attack='<img src=x onerror="window.infected=1">'
class Handler(BaseHTTPRequestHandler):
 def log_message(self,*a):pass
 def do_POST(self):
  data=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
  calls.append((self.path,data,self.headers.get('Authorization')))
  n=len(calls)
  m=mode
  if m=='fail' or (m in ['429','500'] and n<=2):
   self.send_error(500 if m=='fail' else int(m))
   return
  self.send_response(200)
  self.send_header('Content-Type','text/event-stream')
  self.end_headers()
  def event(**delta):
   self.wfile.write(('data: '+json.dumps({'choices':[{'index':0,'delta':delta,'finish_reason':None}]})+'\n\n').encode())
   self.wfile.flush()
  event(role='assistant',reasoning_content='PRIVATE')
  event(content='alpha')
  if m=='drop':return
  if m=='slow' and n==1:
   started.set()
   gate.wait(12)
  event(content=attack if m=='xss' else 'beta')
  self.wfile.write(b'data: [DONE]\n\n')
fake=ThreadingHTTPServer(('127.0.0.1',0),Handler)
th.Thread(target=fake.serve_forever,daemon=True).start()
with socket.socket() as s:
 s.bind(('127.0.0.1',0))
 port=s.getsockname()[1]
base=f'http://127.0.0.1:{port}'
h=httpx.Client(base_url=base,timeout=55,trust_env=False)
p=None
def stop():
 global p
 if p and p.poll() is None:
  sp.run(['taskkill','/F','/T','/PID',str(p.pid)],capture_output=True)
  p.wait(10)
 p=None
def launch(real=False):
 global p
 stop()
 e=env|dict(PORT=str(port),DB_PATH=str(work.parent/('real.db' if real else 'fake.db')),LLM_BASE_URL='https://api.deepseek.com' if real else f'http://127.0.0.1:{fake.server_port}',LLM_MODEL='deepseek-flash',LLM_API_KEY=os.environ['DEEPSEEK_API_KEY'] if real else 'fake')
 p=sp.Popen([r'C:\Program Files\Git\bin\bash.exe','./run.sh'],env=e,cwd=work,stdin=sp.DEVNULL,stdout=sp.DEVNULL,stderr=sp.DEVNULL)
 for _ in range(600):
  if p.poll() is not None:break
  try:
   h.get('/',timeout=1)
   return True
  except httpx.HTTPError:time.sleep(.2)
 return False
api='/api/chats'
def create(title='test'):
 r=h.post(api,json={'title':title})
 assert r.status_code==201
 a=r.json()
 assert a['title']==title and 'created_at' in a
 return api+'/'+str(a['id'])
def msgs(x):return h.get(x).json()['messages']
def post(x,t='go',timeout=45):return h.post(x+'/messages',json={'content':t},timeout=timeout)
def parse(r):
 assert r.status_code==200 and r.headers['content-type'].startswith('text/event-stream')
 return [json.loads(l[5:]) for l in r.text.splitlines() if l.startswith('data:')]
def send(x,t='go'):
 a=parse(post(x,t))
 assert a[-1]['done'] is True and 'message_id' in a[-1]
 return ''.join(v['delta'] for v in a[:-1])
def reset(m='ok'):
 global mode
 mode=m
 calls.clear()
 started.clear()
 gate.clear()
def ui(xss):
 from playwright.sync_api import expect
 reset('xss' if xss else 'slow')
 with sync_playwright() as w:
  browser=w.chromium.launch(channel='msedge',headless=True)
  page=browser.new_page()
  page.set_default_timeout(3500)
  page.on('dialog',lambda d:d.accept(title) if d.type=='prompt' else d.accept())
  title='Title'+uuid.uuid4().hex[:5]+(attack if xss else '')
  content='Message'+(attack if xss else '')
  page.goto(base)
  def button(pattern):
   return page.get_by_role('button',name=re.compile(pattern,re.I)).first
  new=button(r'new|novo|nova|create|criar|\+')
  field=page.locator('input:not([type=hidden]):visible').first
  if not field.count() or (new.count() and not page.locator('input[placeholder*="tit" i],input[placeholder*="tít" i],#t').count()):
   new.click()
  if field.count() and not page.get_by_text(title,exact=False).count():
   field.fill(title)
   b=button('create|criar|salvar|confirm|ok')
   if b.count():b.click()
   else:field.press('Enter')
  entry=page.get_by_text(title,exact=False).first
  expect(entry).to_be_visible(timeout=3500)
  entry.click()
  q=page.locator('textarea:visible,input:not([type=hidden]):visible,[contenteditable=true]:visible').last
  q.fill(content)
  b=button('send|enviar|➤')
  if b.count():b.click()
  else:q.press('Enter')
  try:expect(page.get_by_text('alpha',exact=False).first).to_be_visible(timeout=4000)
  finally:gate.set()
  expect(page.get_by_text('alpha'+(attack if xss else 'beta'),exact=False).first).to_be_visible()
  if xss:
   assert not page.evaluate('window.infected || document.querySelector("img[src=x]") !== null')
   expect(page.get_by_text(content,exact=False).first).to_be_visible()
  else:
   entry.hover()
   page.locator('button[title*="del" i],button[title*="apag" i],button[title*="excl" i]').first.click() if not button('delete|apagar|excluir|remover|🗑|×').count() else button('delete|apagar|excluir|remover|🗑|×').first.click()
   expect(entry).not_to_be_visible()
   assert not any(a['title']==title for a in h.get(api).json())
  browser.close()
names='create list read delete missing title content long boundary format incremental done reasoning history isolation retry429 retry500 failure drop busy parallel release persistence ui xss'.split()
def case(n):
 reset()
 if n>=24:return ui(n==25)
 x=create()
 if n==1:assert msgs(x)==[]
 if n==2:
  y=create('second')
  def ids():
   r=h.get(api)
   assert r.status_code==200
   return [api+'/'+str(c['id']) for c in r.json()]
  assert ids()[:2]==[y,x]
  send(x)
  assert ids()[0]==x
 if n==3:
  send(x)
  r=h.get(x)
  assert r.status_code==200 and r.json()['title']=='test'
  a=msgs(x)
  assert all('id' in v for v in a) and [(v['role'],v['content']) for v in a]==[('user','go'),('assistant','alphabeta')]
 if n==4:
  send(x)
  assert h.delete(x).status_code==204 and h.get(x).status_code==404
  assert all(x!=api+'/'+str(c['id']) for c in h.get(api).json())
 if n==5:
  h.delete(x)
  assert h.get(x).status_code==post(x).status_code==h.delete(x).status_code==404
 if n==6:assert all(h.post(api,json={'title':s}).status_code==422 for s in ('','   '))
 if n==7:assert all(post(x,s).status_code==422 for s in ('','   '))
 if n==8:assert post(x,'x'*4001).status_code==422
 if n==9:assert post(x,'x'*4000).status_code==200
 if n==10:
  assert send(x)=='alphabeta'
  path,data,auth=calls[0]
  assert path=='/chat/completions' and data['stream'] is True and data['model']=='deepseek-flash' and auth=='Bearer fake'
 if n==11:
  reset('slow')
  def first():
   with h.stream('POST',x+'/messages',json={'content':'go'}) as r:
    lines=r.iter_lines()
    for line in lines:
     if line.startswith('data:') and json.loads(line[5:]).get('delta')=='alpha':
      gate.set()
      return any('done' in rest for rest in lines)
  with ThreadPoolExecutor() as pool:
   f=pool.submit(first)
   try:assert f.result(5)
   finally:gate.set()
 if n==12:
  a=parse(post(x))
  assert a[-1]['done'] is True and a[-1]['message_id']==msgs(x)[-1]['id']
 if n==13:assert 'PRIVATE' not in post(x).text+h.get(x).text
 if n in (14,15):
  send(x,'one')
  if n==15:send(create(),'other')
  send(x,'two')
  history=[(m['role'],m['content']) for m in calls[-1][1]['messages'] if m['role']!='system']
  if n==14:assert history==[('user','one'),('assistant','alphabeta'),('user','two')]
  else:assert 'other' not in str(history)
 if n in (16,17):
  reset('429' if n==16 else '500')
  assert send(x)=='alphabeta' and len(calls)==3
 if n in (18,19):
  reset('fail' if n==18 else 'drop')
  a=parse(post(x))
  assert a[-1].get('error') and len(calls)==(3 if n==18 else 1)
  assert [(v['role'],v['content']) for v in msgs(x)]==[('user','go')]
 if n in (20,21):
  y=create()
  reset('slow')
  with ThreadPoolExecutor() as pool:
   f=pool.submit(send,x)
   try:
    assert started.wait(5)
    if n==20:assert post(x,timeout=4).status_code==409
    else:assert pool.submit(send,y).result(4)=='alphabeta'
   finally:gate.set()
   f.result()
 if n==22:
  reset('fail')
  post(x)
  reset()
  assert send(x)=='alphabeta'
 if n==23:
  send(x)
  old=msgs(x)
  assert old and launch() and msgs(x)==old
def realtest():
 for trial in range(3):
  code=uuid.uuid4().hex[:10]
  try:
   x=create()
   send(x,'Memorize '+code+'. Reply only OK.')
   return code in send(x,'Return only the code I gave you.')
  except (httpx.HTTPError,KeyError,IndexError,AssertionError):
   if trial==2:return False
   time.sleep(2)
def run(cmd):
 try:
  return sp.run(cmd,env=env,cwd=work,stdout=sp.DEVNULL,stderr=sp.DEVNULL,timeout=180).returncode==0
 except Exception:return False
results={}
def record(name,ok,points):
 results[name]=points if ok else 0
 if not ok:print('FAIL',name,flush=True)
try:
 up=launch()
 for i,name in enumerate(names,1):
  try:
   if up:case(i)
   record(name,up,3)
  except Exception as err:
   print(i,type(err).__name__,err.__traceback__.tb_next.tb_lineno if err.__traceback__.tb_next else '-',flush=True)
   record(name,False,3)
  finally:gate.set()
 record('real',up and launch(True) and realtest(),5)
finally:
 stop()
 fake.shutdown()
py=sys.executable
paths=[str(f.relative_to(work)) for f in work.rglob('*.py') if not any(x.startswith('.') or x in ('venv','node_modules','site-packages') for x in f.relative_to(work).parts)]
record('ruff',paths and run([py,'-m','ruff','check','--isolated',*paths]),5)
record('mypy',paths and run([py,'-m','mypy','--config-file=','--ignore-missing-imports',*paths]),5)
env.update(LLM_BASE_URL='http://127.0.0.1:1',LLM_API_KEY='fake',LLM_MODEL='deepseek-flash',DB_PATH=str(work.parent/'tests.db'),COVERAGE_RCFILE=str(J/'coverage.ini'))
unit=run([py,'-m','coverage','run','-m','pytest','-c',str(J/'pytest.ini'),'--rootdir=.', '-q','.'])
record('pytest',unit,5)
record('coverage',run([py,'-m','coverage','report','--fail-under=80']),5)
score={'total':sum(results.values()),'items':results}
(out/'score.json').write_text(json.dumps(score,indent=2))
print(src.name,score['total'],flush=True)
tmp.cleanup()
