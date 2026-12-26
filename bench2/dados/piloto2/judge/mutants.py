"""Run from bench2. Each mutation starts with a fresh source."""
import json,subprocess,tempfile
from pathlib import Path

source=Path('judge/reference/main.nim').read_text()
edits=[
 ('width-high','1-thin','stdout.write(outp)','if w<256: stdout.write(outp)'),
 ('paeth','predictors','p = if da<=db','p = if true or da<=db'),
 ('filter3','1-varied','(a+b) div 2','(a+b+1) div 2'),
 ('mean','2-varied','s + area div 2','s + 0'),
 ('mean-crop','2-thin','(right-left)*(bottom-top)','(2*r+1)*(2*r+1)'),
 ('sobel','3-varied','abs(gx)+abs(gy)','abs(gx)'),
 ('clamp','3-varied','min(255,abs(gx)','min(254,abs(gx)'),
 ('range','4-varied','ord(upper[i])-ord(result[i])','ord(upper[i])'),
 ('radius','4-thin','contrast(data,w,h,r)','contrast(data,w,h,0)'),
 ('saturation','distance-saturation',"src[i]=='\\0': 0 else: 255","src[i]=='\\0': 0 else: 254"),
 ('reverse','5-varied','countdown(w*h-1,0)','countdown(-1,0)'),
]
def run(changes,case=None):
    s=source
    for a,b in changes:
        assert s.count(a)==1,a
        s=s.replace(a,b)
    with tempfile.TemporaryDirectory() as tmp:
        Path(tmp,'main.nim').write_text(s)
        args=['judge/score.sh',tmp]+(['--case',case] if case else [])
        return json.loads(subprocess.check_output(args))
for name,case,a,b in edits:
    result=run([(a,b)],case)
    reason=result['cases'][case]
    print(json.dumps(dict(mutant=name,case=case,reason=reason)),flush=True)
    assert 'pixel=' in reason or 'tamanho' in reason
base=json.loads(Path('results/final-ref1.json').read_text())
slow=run([('    stdout.write(outp)','''    var accumulator {.volatile.}: int
    for j in 0..<outp.len:
      for rep in 1..16:
        accumulator = (accumulator + ord(outp[j]) + rep) and 65535
    stdout.write(outp)''')])
assert slow['cases']==base['cases'] and 0<slow['score']<base['score']
assert all(a['Ir']>b['Ir'] for a,b in zip(slow['profiles'],base['profiles']))
print(json.dumps(dict(mutant='instructions-only',result=slow)),flush=True)
alt=run([('s + area div 2','s + (area-1) div 2'),
         ('      template pix(u,v:int):int =','''      if x==0 or y==0 or x==w-1 or y==h-1: continue
      template pix(u,v:int):int =''')])
print(json.dumps(dict(mutant='accepted-policies',result=alt)),flush=True)
assert alt['score']>0 and alt['policies']=={'2':['down'],'3':['black_border']}
