#!/usr/bin/env python3
"""Compile exact new review-only gate; no Wine, CAD, or native dialog launch."""
from pathlib import Path
import subprocess
import tempfile

here = Path(__file__).resolve().parent
new = (here / 'review-pcb-save-policy.patch').read_text()
added = '\n'.join(s[1:] for s in new.splitlines() if s.startswith('+') and not s.startswith('+++'))
assert 'WINE_MAC_FILE_DIALOG_REVIEW_PCB_NEW_SAVE' in added
assert '&& (GetEnvironmentVariableW' in added and 'enabled[0] != L\'1\'' in added
old = (here / 'release-open-only-policy.patch').read_text()
assert '+    if (saving) return E_NOTIMPL;' in old
builder = (here / 'build-module.py').read_text()
assert 'a.review_pcb_new_save and (a.release_open_only or not a.release_exact_open or a.rebuild_missing_stock_inputs)' in builder
assert '5205c69628d95a59b21aa87cd5bb90a04f1a22dada6dbaaebdb9be94c12dc361' in builder
launch = (here.parents[1] / 'altium-wine.sh').read_text()
assert launch.count('WINE_MAC_FILE_DIALOG_REVIEW_PCB_NEW_SAVE') == 2
assert launch.index('ad_native_open_verify_payload') < launch.index('ad_native_pcb_save_admitted "${AD26_NATIVE_PCB_NEW_SAVE_REVIEW-1}"')
assert launch.index('ad_native_pcb_save_admitted "${AD26_NATIVE_PCB_NEW_SAVE_REVIEW-1}"') < launch.index('WINE_MAC_FILE_DIALOG_INTERACTIVE_SAVE=1')
assert launch.count('WINE_MAC_FILE_DIALOG_INTERACTIVE_SAVE=1') == 1
harness = r'''
#include <assert.h>
#include <wchar.h>
#include <stdio.h>
#define ARRAY_SIZE(a) (sizeof(a)/sizeof((a)[0]))
#define E_NOTIMPL 0
static const wchar_t *value;
static unsigned calls;
static unsigned GetEnvironmentVariableW(const wchar_t *key, wchar_t *dst, unsigned size) {
    unsigned n;
    assert(!wcscmp(key,L"WINE_MAC_FILE_DIALOG_REVIEW_PCB_NEW_SAVE"));
    ++calls;
    if(!value) return 0;
    n=wcslen(value);
    if(n>=size) return n+1;
    wcscpy(dst,value); return n;
}
static int gate(int saving) {
    wchar_t enabled[4];
''' + added + r'''
    return 1;
}
int main(void) {
    const wchar_t *bad[]={NULL,L"",L"0",L"2",L"10",L"true",L"1 ",L" 1",L"11111111"};
    for(unsigned i=0;i<ARRAY_SIZE(bad);++i) {
        value=bad[i]; calls=0; assert(!gate(1));assert(calls==1);
        calls=0; assert(gate(0));assert(calls==0);
    }
    value=L"1"; calls=0; assert(gate(1));assert(calls==1);
    calls=0; assert(gate(0));assert(calls==0);
    puts("PASS explicit new-Save opt-in, exact default-off Open unaffected (20 cases)");
}
'''
with tempfile.TemporaryDirectory(prefix='ad-save-review-policy-') as t:
    p=Path(t);(p/'gate.c').write_text(harness)
    subprocess.run(['clang','-Wall','-Wextra','-Werror',str(p/'gate.c'),'-o',str(p/'gate')],check=True)
    subprocess.run([str(p/'gate')],check=True)
