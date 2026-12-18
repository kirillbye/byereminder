import sys,json,re
devices = json.load(sys.stdin)['devices']
available = []
for runtime, rows in devices.items():
    if '.iOS-' not in runtime: continue
    version = tuple(map(int,re.findall(r'\d+',runtime.split('.iOS-')[-1])))
    for row in rows:
        if row.get('isAvailable',True) and row['name'].startswith('iPhone') and 17 <= version[0] <= 26:
            available.append((version,row['name']=='iPhone 17',row['udid']))
if not available: raise SystemExit('No compatible iPhone simulator')
print(max(available)[2])
