"""Reavaliação exploratória, só após o bloco 3. Executar de bench2 com Docker."""
import json, subprocess, sys, tempfile
from pathlib import Path
sys.path.insert(0, 'judge')
import score

subprocess.run(['sha256sum','--quiet','-c','freeze.sha256'],check=True)
assert subprocess.check_output(['docker','image','inspect','--format','{{.Id}}',score.IMAGE],text=True).strip()==Path('results/judge.id').read_text().strip()
for name in ('A1','B1','C1','B2','C2','A2','C3','A3','B3'):
    result=json.loads(Path('results',name,'score.json').read_text())
    if result.get('build_error')!=137:
        continue
    # O operador confere o evento oom no intervalo da compilação.
    if name not in sys.argv[1:]:
        print(name, 'verificar evento oom')
        continue
    original=score.subprocess.run
    def compile_only(cmd,*args,**kw):
        if cmd[:len(score.BASE)]==score.BASE and '120' in cmd and '/out/camera' in ' '.join(cmd):
            cmd=cmd.copy()
            assert cmd[cmd.index('--memory')+1]=='1g'
            cmd[cmd.index('--memory')+1]='2500m'
            print(name, 'compilação com 2500 MiB')
        return original(cmd,*args,**kw)
    score.subprocess.run=compile_only
    try:
        with tempfile.TemporaryDirectory() as tmp:
            alt=score.evaluate(Path('runs',name),None,Path(tmp))
    finally:
        score.subprocess.run=original
    with Path('results',name,'sensitivity.json').open('x') as out:
        json.dump(alt,out,indent=2,ensure_ascii=False)
    print(name,alt['score'],alt.get('build_error'))
