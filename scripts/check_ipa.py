import sys, zipfile, plistlib
with zipfile.ZipFile(sys.argv[1]) as z:
    root = 'Payload/ByeReminder.app/'
    assert not z.testzip()
    assert len(set(z.namelist())) == len(z.namelist())
    for name in ['ByeReminder','Assets.car','Info.plist','Chime.wav','Ripple.wav','Pulse.wav',
                 'ru.lproj/Localizable.strings','en.lproj/Localizable.strings']:
        assert z.getinfo(root+name).file_size > 0, name
    p=plistlib.loads(z.read(root+'Info.plist'))
    assert p['CFBundleIdentifier']=='com.byereminder.app' and p['CFBundleExecutable']=='ByeReminder'
    assert p['MinimumOSVersion'].startswith('17.')
    assert p['CFBundleSupportedPlatforms']==['iPhoneOS']
    assert 'UIBackgroundModes' not in p
    print('IPA structure OK')
