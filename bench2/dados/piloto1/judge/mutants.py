"""Materializa dez mutações independentes e testa a perda no caso previsto."""
import json,tempfile,shutil,subprocess
from pathlib import Path
edits={
'G3':('key is not None and key in s["cache"]','False'),
'M1_1':('== sku.casefold()', '== sku'),
'M2_3':('T[str(batch["lot_id"])]','0'),
'M3_4':('B[str(o["product_id"])][o["bom_version"] - 1]', 'B[str(o["product_id"])][-1]'),
'M4_5':('worked_minutes=sum((z - a) // minute for a, z in spans(x))','worked_minutes=(dt(b["at"])-dt(x["started_at"]))//minute'),
'M5_4':('minutes_late=(t - dt(o["due"])) // minute','minutes_late=0'),
'M6_3':('batch["blocked"] = not approved(batch)','batch["blocked"] = False'),
'M7_3':('unit_cost=rounded(', 'unit_cost=int('),
'M8_5':('if sku[0] in "=+-@":','if False:'),
'M2_4':('need(not batch["reserved"], "LOT_RESERVED")','pass'),
}
for key,(old,new) in edits.items():
 with tempfile.TemporaryDirectory() as tmp:
  root=Path(tmp)/'mutant'
  shutil.copytree('reference',root)
  path=root/'app.py'
  original=path.read_text()
  assert old in original,old
  path.write_text(original.replace(old,new,1))
  r=json.loads(subprocess.check_output(['./score.sh',str(root),key]))
  problem=r['tests'][key]
  print(json.dumps(dict(case=key,before=old,after=new,lost=2 if problem!='ok' else 0,trace=problem)),flush=True)
  assert 'AssertionError' in problem,problem
