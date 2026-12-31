#!/usr/bin/env python3
"""Bounded release asset scan; report filenames/categories, not matched contents.

Legacy byte-identical RC2 binaries may retain old compiler debug paths.
No new local-path, private-key/token patterns or design file suffixes are allowed.
"""
from pathlib import Path
import argparse, hashlib, re, tarfile
def sha(b):return hashlib.sha256(b).hexdigest()
p=argparse.ArgumentParser()
p.add_argument('--dist',type=Path,required=True);p.add_argument('--rc2-dist',type=Path,required=True)
p.add_argument('--tag',default='v1.6.2-rc3')
p.add_argument('--extra-private-prefix', action='append', default=[], help='additional local prefixes checked privately, never logged')
a=p.parse_args()
home=str(Path.home()).encode()
username=Path.home().name.encode()
path_tokens=(home+b'/',b'\\Users\\'+username+b'\\',*(x.encode() for x in a.extra_private_prefix if x))
token_match=[rb'github_pat_[A-Za-z0-9_]{30,}',rb'gh[pousr]_[A-Za-z0-9]{30,}',
             rb'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----']
design=re.compile(r'\.(?:SchDoc|PcbDoc|PrjPcb|SchLib|PcbLib|Dsn|lic|p12|pfx|key)$',re.I)
def read_members(archive):
    with tarfile.open(archive) as t:
        return {m.name:t.extractfile(m).read() for m in t if m.isfile()}
old=read_members(a.rc2_dist/'altium-wine-modules-v1.6.2-rc2.tar.gz')
legacy=[]
for filename in (f'altium-wine-kit-{a.tag}.tar.gz',f'altium-wine-modules-{a.tag}.tar.gz',f'altium-wine-source-{a.tag}.tar.gz'):
    members=read_members(a.dist/filename)
    for name,b in members.items():
        if design.search(name):
            raise SystemExit(f'unexpected design/credential filename suffix: {name}')
        if any(re.search(x,b) for x in token_match):
            raise SystemExit(f'potential secret syntax: {name}')
        if any(x.lower() in b.lower() or x.lower().decode().encode('utf-16le') in b.lower() for x in path_tokens):
            if filename.startswith('altium-wine-modules-') and name in old and sha(b)==sha(old[name]):
                legacy.append(name)
            else:
                raise SystemExit(f'new or changed private local path: {name}')
    print(f'{filename}: no new private path, secret syntax or design/key suffix hits')
for name in legacy: print('Legacy byte-identical RC2 compiler path remains:',name)
print(f'Legacy identical module path hits: {len(legacy)}')
# Other corresponding source assets retain exact prior public bytes, not
# altered/extracted user data. New Wine source alias equals old Wine source.
for path in a.dist.iterdir():
    if path.name.startswith(('altium-wine-','SHA256SUMS','install.sh')):continue
    oldname='wine-11.16.tar.xz' if path.name=='wine-11.16-native-open-source.tar.xz' else path.name
    oldsource=a.rc2_dist/oldname
    if not oldsource.is_file() or sha(path.read_bytes())!=sha(oldsource.read_bytes()):
        raise SystemExit(f'unverified different corresponding source asset: {path.name}')
for path in (a.dist/'install.sh',a.dist/'SHA256SUMS'):
    b=path.read_bytes()
    if any(x in b for x in path_tokens) or any(re.search(x,b) for x in token_match):
        raise SystemExit(f'private path/secret syntax in {path.name}')
print('PASS unchanged public corresponding source assets and clean installer/manifest scan')
