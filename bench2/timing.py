import sys,json,datetime,pathlib
for name in sys.argv[1:]:
 with open('logs/'+name+'.jsonl') as f:events=list(map(json.loads,f))
 results=[e for e in events if e.get('type')=='result']
 if not results or not events[0].get('written_at') or not results[-1].get('written_at'):
  pathlib.Path('results',name,'timing.json').write_text(json.dumps(dict(elapsed_s='n/d')))
  continue
 t0=events[0]['written_at']
 t1=results[-1]['written_at']
 dt=datetime.datetime.fromisoformat
 out=dict(start=t0,finish=t1,elapsed_s=(dt(t1)-dt(t0)).total_seconds(),results=len(results),duration_ms=[e.get('duration_ms') for e in results],totals=[e.get('total_cost_usd') for e in results])
 print(name,"timing")
 pathlib.Path('results',name,'timing.json').write_text(json.dumps(out,indent=2)+'\n')
