from pathlib import Path
import subprocess,re
secret=subprocess.check_output([__import__('os').environ['BENCH_TOKEN_HELPER']],stderr=subprocess.DEVNULL).strip()
assert len(secret)>20
signature=re.compile(rb'sk-ant-[A-Za-z0-9_-]{30,}|-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----|(?:ghp_|github_pat_)[A-Za-z0-9_]{32,}|AKIA[A-Z0-9]{16}|Bearer [a-zA-Z0-9_.-]{45,}')
for root in ('runs','logs','results'):
 count=links=0
 hits=[]
 for path in Path(root).rglob('*'):
  if path.is_symlink():
   links+=1
   continue
  if not path.is_file():continue
  count+=1
  with path.open('rb') as file:
   last=b''
   while chunk:=file.read(1024*1024):
    block=last+chunk
    if secret in block or signature.search(block):
     hits.append(str(path))
     break
    last=block[-512:]
 print(root,count,'files',links,'links',len(hits),'matches',hits[:8])
