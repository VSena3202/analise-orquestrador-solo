"""Controles posteriores à crítica. Sem gravação nas pastas originais. Saída JSON."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json, subprocess as sp, sys
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'judge'))
import score as j
base=root/'dados/principal'
image=sp.check_output(['docker','image','inspect','--format','{{.Id}}',j.IMAGE],text=True).strip()
assert image==(base/'results/judge.id').read_text().strip()
records={'image':image,'build':{},'C3':[]}
for case in ('C3','B1','B1-sem-lto'):
    with TemporaryDirectory() as temp:
        work=Path(temp)/'project'
        target=Path(temp)/'bin'
        target.mkdir()
        for src in (base/'runs'/case[:2]).rglob('*.nim'):
            p=work/src.relative_to(base/'runs'/case[:2])
            p.parent.mkdir(parents=True,exist_ok=True)
            p.write_bytes(src.read_bytes())
        if case.endswith('sem-lto'):
            p=work/'main.nim'
            assert p.read_text().count('-flto')==2
            p.write_text(p.read_text().replace('-flto',''))
        cmd=j.BASE+['-v',f'{work}:/work:ro','-v',f'{target}:/out',j.IMAGE,'timeout','120','sh','-ec',
                    '"$@" && cp /tmp/camera /out/camera','sh',*j.BUILD]
        b=sp.run(cmd,capture_output=True,text=True)
        records['build'][case]=dict(exit=b.returncode,stderr=b.stderr)
        print(case,b.returncode,file=sys.stderr,flush=True)
        if case!='C3' or b.returncode:
            continue
        args=j.BASE+['-i','--read-only','--tmpfs','/tmp:size=128m,nosuid,nodev','-v',f'{target}:/app:ro',
                     j.IMAGE,'python3','-B','-c',(j.HERE/'driver.py').read_text()]
        with sp.Popen(args,stdin=sp.PIPE,stdout=sp.PIPE) as pipe:
            for op in range(1,6):
                frames=j.workload(op)
                for label,group in [('lote',frames),('sem_estreito',[x for x in frames if x[2]>=128])]+[
                        (f'{x[2]}x{x[3]}',[x]) for x in frames]:
                    raw,ir=j.call(pipe,group,'callgrind')
                    j.check(group,raw,{2:['up'],3:['replicate']})
                    records['C3'].append(dict(op=op,entrada=label,pixels=len(raw),Ir=ir))
            pipe.stdin.close()
            assert pipe.wait()==0
print(json.dumps(records,indent=2))
