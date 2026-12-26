"""Juiz. O argumento opcional --case é exclusivo da validação de mutantes."""
import argparse,json,os,shutil,subprocess,tempfile
from pathlib import Path
from cases import encode,suites,workload
from oracle import expected,RULES

HERE=Path(__file__).resolve().parent
WEIGHTS=(2.3422,2.8577,1.9778,5.5827,3.0324)
MEMORY_CENTER=3276800
MIB=1<<20
IMAGE='bench2-nim'
BASE=['docker','run','--rm','--init','--network','none','--memory','1g','--pids-limit','64',
      '--user',f'{os.getuid()}:{os.getgid()}','--cap-drop','ALL','--security-opt','no-new-privileges']
BUILD=['nim','c','--skipUserCfg:on','--skipParentCfg:on','--skipProjCfg:on','--mm:arc',
       '-d:useMalloc','-d:danger','--opt:speed','--hints:off','--out:/tmp/camera','main.nim']

def call(pipe,frames,tool='native'):
    data=encode(frames)
    pipe.stdin.write(json.dumps([len(data),tool]).encode()+b'\n'+data)
    pipe.stdin.flush()
    line=pipe.stdout.readline()
    if not line:raise RuntimeError('driver interrompido, conferir Docker')
    meta,n=json.loads(line)
    result=pipe.stdout.read(n)
    if 'error' in meta:raise ValueError(meta['error'])
    return result,meta.get('counter')

def check(frames,raw,modes):
    pos=0
    for i,frame in enumerate(frames):
        op,_,w,h,_=frame
        got=raw[pos:pos+w*h]
        options=modes.get(op,[None])
        valid=[]
        for mode in options:
            want=expected(frame,mode)
            if got==want:valid.append(mode)
        if not valid:
            offset=next((j for j,(a,b) in enumerate(zip(got,want)) if a!=b),len(got))
            raise ValueError(f'op={op} quadro={i} pixel={offset} políticas={options}')
        if op in modes:modes[op]=valid
        pos+=w*h
    if len(raw)!=pos:raise ValueError(f'tamanho {len(raw)}, esperado {pos}')

def evaluate(src,case,tmp):
    out={'score':0,'cases':{},'profiles':[],'policies':{k:list(v) for k,v in RULES.items()}}
    project=tmp/'project'
    project.mkdir()
    for path in src.rglob('*'):
        if path.is_file() and path.suffix in ('.nim','.nims') and not path.is_symlink():
            target=project/path.relative_to(src)
            target.parent.mkdir(exist_ok=True,parents=True)
            shutil.copyfile(path,target)
    binpath=tmp/'bin'
    binpath.mkdir()
    cmd=BASE+['-v',f'{project}:/work:ro','-v',f'{binpath}:/out',IMAGE,'timeout','120','sh','-ec',
              '"$@" && cp /tmp/camera /out/camera','sh',*BUILD]
    build=subprocess.run(cmd)
    if build.returncode:
        out['build_error']=build.returncode
        return out
    pipe=subprocess.Popen(BASE+['-i','--read-only','--tmpfs','/tmp:size=128m,nosuid,nodev',
                         '-v',f'{binpath}:/app:ro',IMAGE,'python3','-B','-c',(HERE/'driver.py').read_text()],
                         stdin=subprocess.PIPE,stdout=subprocess.PIPE)
    try:
        for name,frames in suites():
            if case and name!=case:continue
            try:
                raw,_=call(pipe,frames)
                check(frames,raw,out['policies'])
                out['cases'][name]='ok'
            except ValueError as err:
                out['cases'][name]=str(err)
                if 'timed out' in str(err):break
        if not out['cases']:raise RuntimeError('caso inexistente')
        if case or any(v!='ok' for v in out['cases'].values()):return out
        for op,k in enumerate(WEIGHTS,1):
            frames=workload(op)
            try:
                raw,ir=call(pipe,frames,'callgrind')
                check(frames,raw,out['policies'])
                second,peak=call(pipe,frames,'massif')
                if second!=raw:raise ValueError('diferença no Massif')
                if peak>128*MIB:raise ValueError('pico acima de 128 MiB')
                if min(peak,ir)<=0:raise ValueError('contador inválido')
                ipp=ir/len(raw)
                out['profiles'].append(dict(op=op,pixels=len(raw),Ir=ir,peak_bytes=peak,
                                            Ir_per_pixel=ipp,points=16/(1+(ipp/k)**2)))
            except ValueError as err:
                out['profile_error']=f'op={op} {err}'
                return out
        out['peak_bytes']=max(p['peak_bytes'] for p in out['profiles'])
        out['memory_points']=20/(1+(out['peak_bytes']/MEMORY_CENTER)**4)
        out['score']=round(out['memory_points']+sum(p['points'] for p in out['profiles']),4)
        return out
    finally:
        pipe.stdin.close()
        if pipe.wait()!=0:raise RuntimeError('falha no contêiner do juiz')

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('src',type=Path)
    parser.add_argument('--case')
    args=parser.parse_args()
    if not args.src.is_dir():parser.error('projeto ausente')
    with tempfile.TemporaryDirectory() as tmp:
        print(json.dumps(evaluate(args.src,args.case,Path(tmp)),indent=2,ensure_ascii=False))
