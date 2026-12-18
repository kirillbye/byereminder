"""Repository checks that run on Windows and macOS without third-party modules."""
from pathlib import Path
import json,re,subprocess,sys,struct,wave,plistlib,ast
from xml.etree import ElementTree as ET
base=Path('ByeReminder')
proj=Path('ByeReminder.xcodeproj')
pb=(proj/'project.pbxproj').read_text('utf8')
code='\n'.join(f.read_text('utf8') for f in base.rglob('*.swift'))
info=plistlib.loads((base/'Info.plist').read_bytes())
assert info['CFBundleDisplayName']=='Bye Reminder'
assert info['UIRequiredDeviceCapabilities']==['arm64'] and 'UIBackgroundModes' not in info
assert not list(base.rglob('*.entitlements'))
assert not any(x in code for x in ['URLSession','WKWebView','import StoreKit','import CloudKit','fatalError('])
print('OK 01 bundle and permissions')
ids=re.findall(r'^\s*([0-9A-F]{24}) = \{',pb,re.M)
assert len(ids)==len(set(ids)) and set(ids)==set(re.findall(r'\b[0-9A-F]{24}\b',pb))
assert pb.count('isa = "PBXNativeTarget"')==3
assert 'IPHONEOS_DEPLOYMENT_TARGET = "17.0"' in pb
assert 'PRODUCT_BUNDLE_IDENTIFIER = "com.byereminder.app"' in pb
print('OK 02 project identifiers and deployment target')
scheme=ET.parse(proj/'xcshareddata/xcschemes/ByeReminder.xcscheme')
assert all(x.get('BlueprintIdentifier') in ids for x in scheme.findall('.//BuildableReference'))
assert len(scheme.findall('.//TestableReference'))==2
print('OK 03 shared scheme and test targets')
files=[p for root in [base,Path('Tests'),Path('UITests')] for p in root.rglob('*.swift')]
for p in files:
    assert pb.count('path = "'+p.as_posix()+'";')==1,p
    t=re.sub(r'"(?:\\.|[^"\\])*"|//[^\n]*','',p.read_text('utf8'))
    stack=[]
    for ch in t:
        if ch in '([{': stack.append(ch)
        if ch in ')]}': assert stack.pop()=='([{'[')]}'.index(ch)],p
    assert not stack,p
print('OK 04 source references and balanced delimiters',len(files))
all_keys=[]
for lang in ['en','ru']:
    d=base/'Localization'/(lang+'.lproj')
    assert 'NSContactsUsageDescription' in (d/'InfoPlist.strings').read_text('utf8')
    lines=(d/'Localizable.strings').read_text('utf8').splitlines()
    keys=[re.fullmatch(r'"(.+)" = ".+";',line).group(1) for line in lines]
    assert len(set(keys))==len(keys)
    all_keys.append(set(keys))
assert all_keys[0]==all_keys[1]
missing=set(re.findall(r'\bL\("([^"]+)"',code))-all_keys[0]
assert not missing,missing
print('OK 05 literal localization coverage and key parity',len(keys))
assets=base/'Resources/Assets.xcassets/AppIcon.appiconset'
icon=json.loads((assets/'Contents.json').read_text('utf8'))['images'][0]
data=(assets/icon['filename']).read_bytes()
assert data[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack('>II',data[16:24])==(1024,1024) and data[25]==2
print('OK 06 RGB app icon')
for name in ['Chime','Pulse','Ripple']:
    p=base/'Resources'/(name+'.wav')
    assert p.as_posix() in pb
    with wave.open(str(p)) as f:
        assert f.getcomptype()=='NONE' and f.getsampwidth()==2 and f.getnchannels()==1
        assert 0 < f.getnframes()/f.getframerate() < 30
        assert any(f.readframes(f.getnframes()))
print('OK 07 three PCM sounds')
for p in Path('scripts').glob('*.py'): ast.parse(p.read_text('utf8'))
workflow=Path('.github/workflows/build.yml').read_text('utf8')
for key in ['workflow_dispatch:','branches: [main]','types: [published]','xcodebuild test','scripts/package.sh','gh release upload','build/ByeReminder.ipa']:
    assert key in workflow,key
assert not any(p.suffix in {'.p12','.mobileprovision','.pem','.key'} for p in base.rglob('*'))
print('OK 08 CI steps, Python syntax and private file exclusions')
def choose(devices):
    return subprocess.run([sys.executable,'scripts/simulator.py'],input=json.dumps({'devices':devices}),text=True,capture_output=True)
sample={'com.apple.CoreSimulator.SimRuntime.iOS-26-2':[
    {'name':'iPad','udid':'no'},{'name':'iPhone 17','udid':'a'},
    {'name':'iPhone 17','udid':'b','isAvailable':False}],
    'com.apple.CoreSimulator.SimRuntime.iOS-18-0':[{'name':'iPhone 15','udid':'c'}]}
assert choose(sample).stdout.strip()=='a' and choose({}).returncode!=0
print('OK 09 simulator selection and empty inventory handling')
