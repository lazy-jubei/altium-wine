"""Build-time only, fail-closed exact observed stock v3 reference.
This local reviewed file must be added only after real diagnostic QA;
no CLI digest, environment value, fallback or synthetic default.
"""
import json
import re
from pathlib import Path

DIAGNOSTIC_SHA = '92c58b8555bb1a57478525d4c0875edf6bb8a30e2094deec244532323d6de300'
SHAPE = dict(version=3, options=0x02000200, filters=67, sinks=1, custom=0,
             index=0, setfolder=1, defaultfolder=1, initialfolder=1,
             default_present=0, filename_present=0)

def make_header(ref):
    if not isinstance(ref, dict) or set(ref) != {'schema', 'diagnostic_sha256', 'observations'}:
        raise ValueError('Unexpected reference schema')
    if ref['schema'] != 'ADOpenMasks-v3' or ref['diagnostic_sha256'] != DIAGNOSTIC_SHA:
        raise ValueError('Unexpected observed diagnostic identity')
    obs = ref['observations']
    if not isinstance(obs, list) or len(obs) != 2:
        raise ValueError('Two matching independent actual stock Open observations required')
    digests=[]
    for sample in obs:
        if not isinstance(sample, dict) or set(sample) != {*SHAPE, 'sha256'}:
            raise ValueError('Unexpected profile observation fields')
        if any(type(sample[k]) is not int or sample[k] != v for k,v in SHAPE.items()):
            raise ValueError('Observed shape does not match exact reviewed X2 Open profile')
        digest=sample['sha256']
        if not isinstance(digest,str) or not re.fullmatch('[0-9a-f]{64}',digest):
            raise ValueError('Invalid v3 digest')
        digests.append(digest)
    if digests[0] != digests[1]:
        raise ValueError('Observed profile fingerprints disagree')
    raw=bytes.fromhex(digests[0])
    return '/* Actual reviewed stock v3 reference, compiled in. */\nstatic const unsigned char ad_open_profile_expected[32] = {\n    '+', '.join(f'0x{v:02x}' for v in raw)+'\n};\n'

def write_header(ref_path, output):
    ref_path=Path(ref_path)
    if not ref_path.is_file():
        raise SystemExit('No reviewed real stock Open reference; exact Open build withheld')
    try:
        header=make_header(json.loads(ref_path.read_text()))
    except (ValueError, OSError) as e:
        raise SystemExit(f'Refused Open reference: {e}')
    Path(output).write_text(header)
