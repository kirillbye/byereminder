import pathlib, re
versions = []
for p in pathlib.Path('/Applications').glob('Xcode_26*.app'):
    if re.fullmatch(r'Xcode_26(\.\d+)*',p.stem):
        versions.append((tuple(map(int,p.stem[6:].split('.'))), p))
if not versions:
    raise SystemExit('Xcode 26 not found')
print(max(versions)[1]/'Contents/Developer')
