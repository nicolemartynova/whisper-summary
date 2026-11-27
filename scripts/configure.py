#!/usr/bin/env python3
"""Configure a fresh extracted source package for your Apple identity."""
import argparse, pathlib, plistlib, re
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--bundle', required=True)
p.add_argument('--team', default='')
p.add_argument('--local-only', action='store_true')
a = p.parse_args()
if not re.fullmatch(r'[A-Za-z][A-Za-z0-9-]*(?:\.[A-Za-z0-9-]+){2,}', a.bundle):
    p.error('Use a reverse-DNS Bundle ID, for example com.yourname.WhisperSummary')
if a.team and not re.fullmatch(r'[A-Z0-9]{10}', a.team): p.error('Team ID must contain 10 uppercase letters/digits')
root = pathlib.Path(__file__).resolve().parents[1] / 'App'
project = root/'WhisperSummary.xcodeproj/project.pbxproj'
if 'org.example.WhisperSummary' not in project.read_text():
    p.error('Already configured. Start from a fresh extracted archive to change identity or mode.')
for f in root.rglob('*'):
    if 'Vendor' in f.parts or not f.is_file(): continue
    if f.suffix in ('.swift','.plist','.entitlements','.yml','.pbxproj'):
        text = f.read_text().replace('org.example.WhisperSummary',a.bundle)
        text = re.sub(r'((?:DEVELOPMENT_TEAM|DevelopmentTeam) = )"";',lambda m:m[1]+'"'+a.team+'";',text)
        text = text.replace('DEVELOPMENT_TEAM: ""','DEVELOPMENT_TEAM: "'+a.team+'"')
        f.write_text(text)
if a.local_only:
    for name in ('Mac.entitlements','Phone.entitlements'):
        f=root/name; data=plistlib.loads(f.read_bytes())
        data={k:v for k,v in data.items() if 'icloud' not in k and 'aps-environment' not in k}
        f.write_bytes(plistlib.dumps(data))
    f=root/'Notes/NotesApp.swift'; text=f.read_text()
    text=text.replace('Root(cloud:cloud).id(cloud)','Root(cloud:false).id(false)')
    text=text.replace('get:{ !choseAccount && !syncEnabled }','get:{ false }')
    text=text.replace('Toggle("Синхронизировать записи через iCloud",isOn:$cloud)','Text("Локальная библиотека: iCloud отключён в этой сборке.")')
    text=text.replace('Text("На новом устройстве войди в тот же Аккаунт Apple в системных настройках и включи этот переключатель. Записи появятся после синхронизации.").font(.caption)','Text("Записи хранятся только на этом устройстве.").font(.caption)')
    f.write_text(text)
print('Configured:', a.bundle, '|', 'local only' if a.local_only else 'iCloud.'+a.bundle)
print('Open App/WhisperSummary.xcodeproj and review Signing & Capabilities for every target.')
