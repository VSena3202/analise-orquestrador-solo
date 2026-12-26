"""Execute em bench2 após medir os controles e reavaliar os projetos arquivados."""
import json
from pathlib import Path
from statistics import stdev
from calibrate import anchors
from score import WEIGHTS, MEMORY_CENTER

def read(path):
    return json.loads(Path(path).read_text())

refs = [read(f'results/final-ref{i}.json') for i in (1,2,3)]
assert refs[0] == refs[1] == refs[2]
assert anchors(refs[0], read('results/vector.json')) == (WEIGHTS, MEMORY_CENTER)

def spread(label, values):
    print(label, values, 'amplitude', round(max(values)-min(values),4),
          'desvio amostral', round(stdev(values),4))

spread('referência', [r['score'] for r in refs])
before, after = [], []
for name in ('A1', 'B1', 'C1'):
    old = read(f'results-piloto2/{name}/score.json')
    new = read(f'results/replay-{name}.json')
    assert old['cases'] == new['cases'] and old['policies'] == new['policies']
    assert len(new['profiles']) == 5
    for p,q in zip(old['profiles'],new['profiles']):
        for key in ('op','pixels','Ir','peak_bytes'):
            assert p[key] == q[key], (name,key,p,q)
    before.append(old['score'])
    after.append(new['score'])
    print(name, old['score'], new['score'], 'memória', new['memory_points'])
spread('antes', before)
spread('depois', after)
