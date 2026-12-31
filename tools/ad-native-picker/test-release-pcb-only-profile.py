#!/usr/bin/env python3
"""Host C tests of the actual release-only guard + prior exact Save predicate.

No Wine or GUI execution. Open and four-filter schematic Save stay stock
until actual ordered masks are recorded; do not use synthetic masks as proof.
"""
from pathlib import Path
import subprocess
import tempfile

here=Path(__file__).resolve().parent
scope=(here/'release-pcb-only-profile.patch').read_text()
source='\n'.join(l[1:] for l in scope.splitlines() if l.startswith('+') and not l.startswith('+++'))
first=source[source.index('    if (wcsicmp(name, L"X2.EXE")'):source.index('    /* Do not let any generic')]
last=source[source.index('    if (!interactive_save)'):]
previous=(here/'interactive-new-save.patch').read_text()
post='\n'.join(l[1:] for l in previous.splitlines() if l.startswith(('+',' ')) and not l.startswith('+++'))
predicate=post[post.index('    interactive_save = saving && !legacy'):post.index('    interactive = interactive || interactive_save;')]
assert 'count == 4 || (count == 5' in predicate # narrowed by exact first gate
assert 'WINE_MAC_FILE_DIALOG_INTERACTIVE_PCB_SAVE' in predicate
builder=(here/'build-module.py').read_text()
assert builder.index('if a.interactive_new_save:') < builder.index('if a.release_pcb_only:')
assert "a.headless_qa or a.callback_diagnostic or a.legacy_diagnostic or a.pcb_stock_format_diagnostic" in builder
harness=r'''
#include <wchar.h>
#include <stdint.h>
#include <assert.h>
#include <stdio.h>
#define wcsicmp wcscasecmp
#define ARRAY_SIZE(x) (sizeof(x)/sizeof((x)[0]))
#define FOS_DONTADDTORECENT 0x02000000
#define FOS_NOREADONLYRETURN 0x00008000
#define FOS_PATHMUSTEXIST 0x00000800
#define E_NOTIMPL 0
#define PROFILE 0x02008800
static unsigned flags = 15;
static unsigned GetEnvironmentVariableW(const wchar_t *name,wchar_t *dst,unsigned size) {
    unsigned bit = !wcscmp(name,L"WINE_MAC_FILE_DIALOG_RELEASE_PCB_ONLY") ? 1 :
      !wcscmp(name,L"WINE_MAC_FILE_DIALOG_INTERACTIVE_PCB_SAVE") ? 2 :
      !wcscmp(name,L"WINE_MAC_FILE_DIALOG_INTERACTIVE_SAVE") ? 4 :
      !wcscmp(name,L"WINE_MAC_FILE_DIALOG_SAVE") ? 8 : 0;
    if ((flags & bit) && size>1) { dst[0]=L'1'; dst[1]=0; return 1; }
    return 0;
}
static const wchar_t *PathFindExtensionW(const wchar_t *p) { const wchar_t *q=wcsrchr(p,L'.'); return q ? q : L""; }
typedef struct { const wchar_t *pszSpec; } Filter;
typedef struct { unsigned filetypeindex, options; int psi_setfolder,psi_defaultfolder;
    const wchar_t *default_ext,*set_filename; Filter *filterspecs; } Dialog;
static int accept(const wchar_t *name,int legacy,int saving,unsigned count,unsigned sinks,Dialog *This) {
    wchar_t enabled[4]; int interactive_save;
''' + first + '\n' + predicate + '\n' + last + r'''
    return 1;
}
int main(void) {
    Filter masks[5]={{L"*.PcbDoc"},{L"*.PCB"},{L"*.pcb"},{L"*.PcbDoc"},{L"*.PcbDoc"}};
    Dialog d={0,PROFILE,1,1,L"PcbDoc",L"Fixture.PcbDoc",masks};
    assert(accept(L"X2.EXE",0,1,5,1,&d));
    assert(accept(L"x2.exe",0,1,5,1,&d));
    assert(!accept(L"DXP.EXE",0,1,5,1,&d));
    assert(!accept(L"CircuitMaker.exe",0,1,5,1,&d));
    assert(!accept(L"X2.EXE",1,1,5,1,&d));
    assert(!accept(L"X2.EXE",0,0,67,1,&d));
    assert(!accept(L"X2.EXE",0,1,4,1,&d));
    assert(!accept(L"X2.EXE",0,1,5,0,&d));
    assert(!accept(L"X2.EXE",0,1,5,2,&d));
    d.filetypeindex=3;assert(!accept(L"X2.EXE",0,1,5,1,&d));d.filetypeindex=0;
    d.psi_setfolder=0;assert(!accept(L"X2.EXE",0,1,5,1,&d));d.psi_setfolder=1;
    d.psi_defaultfolder=0;assert(!accept(L"X2.EXE",0,1,5,1,&d));d.psi_defaultfolder=1;
    d.options|=0x2;assert(!accept(L"X2.EXE",0,1,5,1,&d));d.options=PROFILE;
    d.default_ext=L"SchDoc";assert(!accept(L"X2.EXE",0,1,5,1,&d));d.default_ext=L"PcbDoc";
    d.set_filename=L"Fixture.SchDoc";assert(!accept(L"X2.EXE",0,1,5,1,&d));d.set_filename=L"Fixture.PcbDoc";
    masks[2].pszSpec=L"*.PcbDoc";assert(!accept(L"X2.EXE",0,1,5,1,&d));masks[2].pszSpec=L"*.pcb";
    for (unsigned i=1;i<=8;i*=2) { flags=15^i; assert(!accept(L"X2.EXE",0,1,5,1,&d)); }
    flags=15;assert(accept(L"X2.EXE",0,1,5,1,&d));
    puts("PASS partial release PCB-only C guard (21 cases), known exact stock masks and no-sink/legacy/Open refusals");
}
'''
with tempfile.TemporaryDirectory(prefix='ad-picker-release-profile-') as tmp:
    p=Path(tmp);(p/'test.c').write_text(harness)
    subprocess.run(['clang','-Wall','-Wextra','-Werror',str(p/'test.c'),'-o',str(p/'test')],check=True)
    subprocess.run([str(p/'test')],check=True)
