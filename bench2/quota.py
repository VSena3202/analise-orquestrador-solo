import os,json,urllib.request,urllib.error
req=urllib.request.Request('https://api.anthropic.com/api/oauth/usage',headers={'Authorization':'Bearer '+os.environ['CLAUDE_CODE_OAUTH_TOKEN'],'anthropic-beta':'oauth-2025-04-20','User-Agent':'claude-code/2.1.353'})
try:
 d=json.load(urllib.request.urlopen(req,timeout=20))
 print(json.dumps({k:{s:v.get(s) for s in ('utilization','resets_at')} for k,v in d.items() if k.startswith(('five_hour','seven_day')) and isinstance(v,dict)}))
except urllib.error.HTTPError as e: print('HTTP',e.code,e.headers.get('retry-after'));exit(1)
