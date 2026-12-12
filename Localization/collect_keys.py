import json,glob,plistlib,sys,collections
keys=collections.OrderedDict()
for f in sorted(glob.glob(sys.argv[1]+'/**/*.stringsdata',recursive=True)):
    data=open(f,'rb').read()
    try: d=json.loads(data)
    except Exception:
        d=plistlib.loads(data)
    tables=d.get('tables',{})
    for table,entries in tables.items():
        for e in entries:
            k=e['key']
            target='widget' if 'Widgets' in f else 'app'
            keys.setdefault((table,k),set()).add(target)
out=[{'table':t,'key':k,'targets':sorted(v)} for (t,k),v in keys.items()]
json.dump(out,open(sys.argv[2],'w'),indent=1,ensure_ascii=False)
print(len(out))
