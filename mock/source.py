"""The page AltStore reads to find updates, made from the app file itself (what's in both has to match exactly)."""
import datetime, json, os, plistlib, sys, zipfile
ipa, repo, news = sys.argv[1:4]
z = zipfile.ZipFile(ipa)
i = plistlib.loads(z.read('Payload/Messages.app/Info.plist'))
b, base = i['CFBundleVersion'], f'https://github.com/{repo}/releases'
print(json.dumps({'name': 'My Messages', 'iconURL': base + '/latest/download/icon.png', 'apps': [{
    'name': 'My Messages', 'bundleIdentifier': i['CFBundleIdentifier'], 'developerName': repo.split('/')[0], 'subtitle': 'Your own message archive',
    'localizedDescription': 'Reads the message archive on your own computer.', 'iconURL': base + '/latest/download/icon.png', 'tintColor': '4F46E5', 'category': 'social',
    'versions': [{'version': i['CFBundleShortVersionString'], 'buildVersion': b, 'date': datetime.date.today().isoformat(), 'localizedDescription': news,
                  'downloadURL': f'{base}/download/build-{b}/Messages.ipa', 'size': os.path.getsize(ipa), 'minOSVersion': i['MinimumOSVersion']}],
    'appPermissions': {'entitlements': ['com.apple.security.application-groups'], 'privacy': {k: v for k, v in i.items() if k.endswith('UsageDescription')}}}]}, indent=1))
