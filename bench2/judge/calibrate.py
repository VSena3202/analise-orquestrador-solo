"""Reproduzir K e P0 com dois JSON de controles, sem dados de competidores."""
import json
import math
import statistics
import sys
from pathlib import Path

def anchors(scalar, vector):
    def rates(data):
        assert len(data['cases']) == 42 and set(data['cases'].values()) == {'ok'}
        assert [p['op'] for p in data['profiles']] == list(range(1,6))
        return [p['Ir']/p['pixels'] for p in data['profiles']]
    targets = [min(s/16, v/4) for s,v in zip(rates(scalar), rates(vector))]
    center = statistics.median(targets)
    return tuple(round(math.sqrt(x*center),4) for x in targets), vector['peak_bytes']

if __name__ == '__main__':
    print(anchors(*(json.loads(Path(p).read_text()) for p in sys.argv[1:])))
