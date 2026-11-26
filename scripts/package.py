"""Make compact delivery archives and a SHA-256 manifest; omit build workspaces."""
from pathlib import Path
import hashlib
import json
import zipfile

root=Path(__file__).resolve().parents[1]
with zipfile.ZipFile(root/'laptop2_receiver.zip','w',zipfile.ZIP_DEFLATED) as z:
    for name in ['receiver.py','protocol.py','return_probe.py']:
        z.write(root/'receiver'/name,name)
    for name in ['LAPTOP2_HANDLEIDING.md','PROTOCOL.md']:
        z.write(root/name,name)
files=[]
for name in ['rtl','software','scripts','sim','receiver','release']:
    files.extend(p for p in (root/name).rglob('*') if p.is_file() and '__pycache__' not in p.parts)
files.extend(root.glob('*.md'))
files.extend([root/'constraints.xdc',root/'client.py',root/'laptop2_receiver.zip'])
files.extend(p for p in (root/'reference').iterdir() if p.suffix in ('.md','.patch'))
manifest={p.relative_to(root).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(files)}
(root/'release_manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
with zipfile.ZipFile(root/'data_diode_prototype.zip','w',zipfile.ZIP_DEFLATED) as z:
    for p in files+[root/'release_manifest.json']:
        z.write(p,'data_diode_prototype/'+p.relative_to(root).as_posix())
    for p in (root/'reports').iterdir():
        if p.suffix in ('.rpt','.log','.jsonl','.json') and p.stat().st_size<2_000_000:
            z.write(p,'data_diode_prototype/reports/'+p.name)
print('Created laptop2_receiver.zip, data_diode_prototype.zip and release_manifest.json')
