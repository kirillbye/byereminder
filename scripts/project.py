"""Regenerate the project with Python 3.10+ and no dependencies."""
from pathlib import Path
import hashlib, json, plistlib
from xml.etree import ElementTree as E

base = Path('ByeReminder')
project = Path('ByeReminder.xcodeproj')
scheme = project/'xcshareddata/xcschemes/ByeReminder.xcscheme'
scheme.parent.mkdir(exist_ok=True,parents=True)
plist = dict(CFBundleName='$(PRODUCT_NAME)',CFBundleDisplayName='Bye Reminder',
    CFBundleExecutable='$(EXECUTABLE_NAME)',CFBundleIdentifier='$(PRODUCT_BUNDLE_IDENTIFIER)',
    CFBundleInfoDictionaryVersion='6.0',CFBundlePackageType='APPL',
    CFBundleShortVersionString='$(MARKETING_VERSION)',CFBundleVersion='$(CURRENT_PROJECT_VERSION)',
    CFBundleDevelopmentRegion='en',CFBundleLocalizations=['en','ru'],
    LSRequiresIPhoneOS=True,UIRequiredDeviceCapabilities=['arm64'],
    NSContactsUsageDescription='Import contact birthdays, names and phone numbers for local reminders.',
    UILaunchScreen={},UIDesignRequiresCompatibility=True,
    UISupportedInterfaceOrientations=['UIInterfaceOrientationPortrait'],
    UIApplicationSceneManifest={'UIApplicationSupportsMultipleScenes':False})
(base/'Info.plist').write_bytes(plistlib.dumps(plist))
def uid(name): return hashlib.sha256(name.encode()).hexdigest()[:24].upper()
objects={}
def obj(key,kind,**props):
    identity=uid(key)
    assert identity not in objects, key
    objects[identity]=dict(isa=kind,**props)
    return identity

def configs(key,settings):
    ids=[]
    for mode in ('Debug','Release'):
        s=dict(settings)
        if key=='project':
            s.update(SWIFT_OPTIMIZATION_LEVEL='-Onone' if mode=='Debug' else '-O',
                     ENABLE_TESTABILITY='YES' if mode=='Debug' else 'NO',
                     DEBUG_INFORMATION_FORMAT='dwarf' if mode=='Debug' else 'dwarf-with-dsym',
                     SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG' if mode=='Debug' else '')
        ids.append(obj(key+mode,'XCBuildConfiguration',name=mode,buildSettings=s))
    return obj(key+'configs','XCConfigurationList',buildConfigurations=ids,
               defaultConfigurationIsVisible=0,defaultConfigurationName='Release')

def ref(path,kind,**kw):
    return obj(path,'PBXFileReference',path=path,lastKnownFileType=kind,sourceTree='<group>',**kw)
def phase(name,kind,files):
    items=[obj(name+'build'+x,'PBXBuildFile',fileRef=x) for x in files]
    return obj(name+kind,'PBX'+kind+'BuildPhase',files=items,buildActionMask=2147483647,runOnlyForDeploymentPostprocessing=0)

resources=[ref('ByeReminder/Resources/Assets.xcassets','folder.assetcatalog')]
resources += [ref(p.as_posix(),'audio.wav') for p in sorted(base.rglob('*.wav'))]
for f in ['InfoPlist.strings','Localizable.strings']:
    children=[ref(f'ByeReminder/Localization/{l}.lproj/{f}','text.plist.strings',name=l) for l in ['ru','en']]
    resources.append(obj(f,'PBXVariantGroup',name=f,children=children,sourceTree='<group>'))
groups=[ref('ByeReminder/Info.plist','text.plist.xml')]
products=[]
targets=[]
app='ByeReminder'
names=[app,app+'Tests',app+'UITests']
root=E.Element('Scheme',LastUpgradeVersion='2600',version='1.7')
build=E.SubElement(root,'BuildAction',parallelizeBuildables='YES',buildImplicitDependencies='YES')
entries=E.SubElement(build,'BuildActionEntries')
test=E.SubElement(root,'TestAction',buildConfiguration='Debug',selectedDebuggerIdentifier='Xcode.DebuggerFoundation.Debugger.LLDB',selectedLauncherIdentifier='Xcode.DebuggerFoundation.Launcher.LLDB',shouldUseLaunchSchemeArgsEnv='YES')
testables=E.SubElement(test,'Testables')
def product_ref(parent,i):
    name=names[i]
    E.SubElement(parent,'BuildableReference',BuildableIdentifier='primary',BlueprintIdentifier=uid(name),
        BuildableName=name+('.xctest' if i else '.app'),BlueprintName=name,ReferencedContainer='container:ByeReminder.xcodeproj')
for i,name in enumerate(names):
    sources = [ref(p.as_posix(),'sourcecode.swift') for p in sorted(Path([app,'Tests','UITests'][i]).rglob('*.swift'))]
    groups.append(obj(name+'group','PBXGroup',name=name,children=sources+([] if i else resources),sourceTree='<group>'))
    file=name+('.xctest' if i else '.app')
    product=obj(file,'PBXFileReference',path=file,explicitFileType='wrapper.cfbundle' if i else 'wrapper.application',sourceTree='BUILT_PRODUCTS_DIR',includeInIndex=0)
    products.append(product)
    settings=dict(PRODUCT_NAME='$(TARGET_NAME)',PRODUCT_BUNDLE_IDENTIFIER='com.byereminder.app'+['','.tests','.uitests'][i],
        TARGETED_DEVICE_FAMILY='1',SWIFT_VERSION='5.0',MARKETING_VERSION='1.0.0',CURRENT_PROJECT_VERSION='1',
        GENERATE_INFOPLIST_FILE='YES' if i else 'NO',LD_RUNPATH_SEARCH_PATHS=['$(inherited)','@executable_path/Frameworks','@loader_path/Frameworks'])
    deps=[]
    if not i:
        settings.update(INFOPLIST_FILE='ByeReminder/Info.plist',ASSETCATALOG_COMPILER_APPICON_NAME='AppIcon')
    else:
        proxy=obj(name+'proxy','PBXContainerItemProxy',containerPortal=uid('project'),proxyType=1,remoteGlobalIDString=uid(app),remoteInfo=app)
        deps=[obj(name+'dep','PBXTargetDependency',target=uid(app),targetProxy=proxy)]
        if i==1: settings.update(TEST_HOST='$(BUILT_PRODUCTS_DIR)/ByeReminder.app/ByeReminder',BUNDLE_LOADER='$(TEST_HOST)')
        else: settings.update(TEST_TARGET_NAME=app)
        product_ref(E.SubElement(testables,'TestableReference',skipped='NO',parallelizable='NO'),i)
    phases=[phase(name,'Sources',sources),phase(name,'Frameworks',[]),phase(name,'Resources',[] if i else resources)]
    kind=['application','bundle.unit-test','bundle.ui-testing'][i]
    targets.append(obj(name,'PBXNativeTarget',name=name,buildConfigurationList=configs(name,settings),buildPhases=phases,
        buildRules=[],dependencies=deps,productName=name,productReference=product,productType='com.apple.product-type.'+kind))
    yes='NO' if i else 'YES'
    product_ref(E.SubElement(entries,'BuildActionEntry',buildForTesting='YES',buildForRunning=yes,buildForProfiling=yes,buildForArchiving=yes,buildForAnalyzing=yes),i)
pg=obj('products','PBXGroup',name='Products',children=products,sourceTree='<group>')
main=obj('main','PBXGroup',children=groups+[pg],sourceTree='<group>')
settings=dict(SDKROOT='iphoneos',IPHONEOS_DEPLOYMENT_TARGET='17.0',CLANG_ENABLE_MODULES='YES',CLANG_ENABLE_OBJC_ARC='YES',
    SUPPORTED_PLATFORMS='iphoneos iphonesimulator',SUPPORTS_MACCATALYST='NO',SWIFT_STRICT_CONCURRENCY='minimal')
pid=obj('project','PBXProject',attributes={'LastUpgradeCheck':'2600','BuildIndependentTargetsInParallel':'YES'},
    buildConfigurationList=configs('project',settings),compatibilityVersion='Xcode 14.0',
    developmentRegion='en',hasScannedForEncodings=0,knownRegions=['en','ru','Base'],mainGroup=main,
    productRefGroup=pg,projectDirPath='',projectRoot='',targets=targets)
def fmt(x,depth=0):
    pad='\t'*depth
    if isinstance(x,dict):
        return '{\n'+''.join(pad+'\t'+k+' = '+fmt(v,depth+1)+';\n' for k,v in x.items())+pad+'}'
    if isinstance(x,list): return '('+''.join(fmt(i,depth+1)+', ' for i in x)+')'
    if isinstance(x,int) or x in objects: return str(x)
    return json.dumps(x)
data=dict(archiveVersion=1,classes={},objectVersion=56,objects=objects,rootObject=pid)
(project/'project.pbxproj').write_bytes(('// !$*UTF8*$!\n'+fmt(data)+'\n').encode())
for action,mode in [('LaunchAction','Debug'),('ProfileAction','Release')]:
    a=E.SubElement(root,action,buildConfiguration=mode)
    product_ref(E.SubElement(a,'BuildableProductRunnable',runnableDebuggingMode='0'),0)
E.SubElement(root,'AnalyzeAction',buildConfiguration='Debug')
E.SubElement(root,'ArchiveAction',buildConfiguration='Release',revealArchiveInOrganizer='YES')
E.indent(root)
E.ElementTree(root).write(scheme,encoding='utf-8',xml_declaration=True)
print(len(objects),'objects generated')
