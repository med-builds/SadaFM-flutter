"""Select a real installed Dynamic Island-capable iPhone simulator."""
import json
import re
import subprocess

info = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '-j']))
candidates = []
for runtime, devices in info['devices'].items():
    if '.iOS-' not in runtime:
        continue
    version = tuple(map(int, re.findall(r'\d+', runtime)))
    for device in devices:
        model = re.fullmatch(r'iPhone (\d+) Pro(?: Max)?', device['name'])
        if device.get('isAvailable') and model and int(model.group(1)) >= 14:
            candidates.append((version, int(model.group(1)), 'Max' not in device['name'], device['udid']))
if not candidates:
    raise SystemExit('No compatible installed Pro iPhone simulator')
print(max(candidates)[-1])
