#!/usr/bin/env python3
"""Static guard proof and synthetic extracted exact final gate test."""
from pathlib import Path
import subprocess,tempfile
p=Path(__file__).parent
patch=(p/'release-open-only-policy.patch').read_text()
guard='    if (saving) return E_NOTIMPL;'
assert ('+'+guard) in patch
assert 'if (wcsicmp(name, L"X2.EXE") || legacy' in patch
build=(p/'build-module.py').read_text()
assert build.index('if a.release_open_only:')>build.index('if a.release_exact_open:')
assert '5205c69628d95a59b21aa87cd5bb90a04f1a22dada6dbaaebdb9be94c12dc361' in build
release=(p.parents[1]/'make-release.sh').read_text()
launch=(p.parents[1]/'altium-wine.sh').read_text()
assert 'ad_native_open_verify_payload "$MODULES/comdlg32.dll"' in release
assert 'NATIVE_OPEN_SOURCE_ASSET' in release
assert 'ad26_native_open_clear' in launch and 'WINE_MAC_FILE_DIALOG_RELEASE_OPEN_EXACT=1' in launch
# Qualified release launcher narrow Save gate, separate from Open-only builder.
assert launch.count('WINE_MAC_FILE_DIALOG_INTERACTIVE_SAVE=1') == 1
assert 'ad_native_pcb_save_admitted "${AD26_NATIVE_PCB_NEW_SAVE_REVIEW-1}"' in launch
with tempfile.TemporaryDirectory(prefix='open-only-policy-test-') as t:
    d=Path(t)
    (d/'guard.c').write_text('#include <assert.h>\n#define E_NOTIMPL 0\nstatic int gate(int saving){\n'+guard+'\nreturn 1;\n}\nint main(void){assert(!gate(1));assert(gate(0));}\n')
    subprocess.run(['clang','-Wall','-Wextra','-Werror',str(d/'guard.c'),'-o',str(d/'guard')],check=True)
    subprocess.run([str(d/'guard')],check=True)
print('PASS exact Open-only Save refusal and source package/launcher wiring')
