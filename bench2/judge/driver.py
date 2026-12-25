"""Executado no contêiner sem rede. Recebe um lote de cada vez, sem oráculo."""
import json, os, re, resource, subprocess, sys, tempfile
resource.setrlimit(resource.RLIMIT_FSIZE,(32<<20,32<<20))
for header in sys.stdin.buffer:
    length,tool=json.loads(header)
    data=sys.stdin.buffer.read(length)
    meta={}
    result=b''
    with tempfile.TemporaryDirectory() as tmp, tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as inp:
        path=tmp+'/profile'
        args=[]
        if tool=='callgrind':
            args=['valgrind','--tool=callgrind','--callgrind-out-file='+path]
        if tool=='massif':
            args=['valgrind','--tool=massif','--pages-as-heap=yes','--peak-inaccuracy=0',
                  '--time-unit=B','--massif-out-file='+path]
        try:
            # A fragmented pipe changes libc's short-read loop and Ir.
            # Native cases exercise pipes, profiled cases use identical regular files.
            if args:
                inp.write(data)
                inp.seek(0)
            source={'stdin':inp} if args else {'input':data}
            p=subprocess.run(args+['/app/camera'],**source,stdout=out,stderr=subprocess.DEVNULL,
                             timeout=60 if not args else 180,cwd=tmp,env={'LC_ALL':'C','PATH':'/usr/bin:/bin'})
            if p.returncode:
                meta['error']='exit '+str(p.returncode)
            else:
                out.seek(0)
                result=out.read(8388609)
                if args:
                    pattern=r'^summary: (\d+)' if tool=='callgrind' else r'^mem_heap_B=(\d+)'
                    meta['counter']=max(map(int,re.findall(pattern,open(path).read(),re.M)))
        except (subprocess.TimeoutExpired,OSError,ValueError) as err:
            meta['error']=str(err)[:180]
    print(json.dumps([meta,len(result)]),flush=True)
    sys.stdout.buffer.write(result)
    sys.stdout.buffer.flush()
