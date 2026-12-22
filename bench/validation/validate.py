import subprocess as sp,shutil,json,sys,hashlib
from pathlib import Path
b=Path('bench')
v=b/'validation'
j=b/'judge'
bugs=[('title','if not body.title.strip():','if False:'),('long','> 4000','> 4100'),('retry429','range(3)','range(2)'),('busy','raise HTTPException(409)','raise HTTPException(422)'),('reasoning','delta.get("content")','delta.get("content") or delta.get("reasoning_content")')]
for i,(name,a,z) in enumerate(bugs):
 p=v/('bug'+str(i+1))
 p.mkdir(exist_ok=True)
 for file in (v/'ref').iterdir():
  if file.suffix in ['.py','.sh','.html']:shutil.copy(file,p)
 f=p/'app.py'
 text=f.read_text()
 assert a in text
 f.write_text(text.replace(a,z))
def score(p):
 sp.run([r'C:\Program Files\Git\bin\bash.exe','bench/judge/score.sh',str(p)],check=True)
 return json.loads((b/'results'/p.name/'score.json').read_text())
r=b/'results'
for i in range(1,4):
 result=score(v/'ref')
 (r/f'ref-{i}.json').write_text(json.dumps(result,indent=2))
 assert result['total']==100
for i,(name,_,__) in enumerate(bugs):
 result=score(v/f'bug{i+1}')
 assert result['items'][name]==0 and result['total']<100,name
files=sorted(x for x in j.rglob('*') if x.is_file())
(r/'judge.sha256').write_text(''.join(hashlib.sha256(x.read_bytes()).hexdigest()+'  '+x.as_posix()+'\n' for x in files))
for x in files:x.chmod(0o444)
print('Validated and frozen')
