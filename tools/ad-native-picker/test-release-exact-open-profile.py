#!/usr/bin/env python3
"""Synthetic fixture ONLY; never writes actual observed-reference file."""
import copy, hashlib, importlib.util, subprocess, tempfile
from pathlib import Path
p=Path(__file__).parent
spec=importlib.util.spec_from_file_location('ref',p/'open-profile-reference.py')
ref=importlib.util.module_from_spec(spec); spec.loader.exec_module(ref)
rows=['*.format'+str(i) for i in range(67)]
rows[0]='*.SchDoc;*.PcbDoc;*.PrjPcb'
rows[15]='*.cam;*.g??;*.drr'
digest=hashlib.sha256(b'ADOpenMasks-v3\0'+b''.join(x.lower().encode()+b'\0' for x in rows)).hexdigest()
sample=dict(ref.SHAPE,sha256=digest)
synthetic=dict(schema='ADOpenMasks-v3',diagnostic_sha256=ref.DIAGNOSTIC_SHA,observations=[sample,dict(sample)])
header=ref.make_header(synthetic)
for mutation in ('schema','diagnostic_sha256','observations','mismatch','options','setfolder','defaultfolder','filename_present','index','digest','extra','type'):
    x=copy.deepcopy(synthetic)
    if mutation=='schema':x['schema']='v2'
    elif mutation=='diagnostic_sha256':x['diagnostic_sha256']='0'*64
    elif mutation=='observations':x['observations']=x['observations'][:1]
    elif mutation=='mismatch':x['observations'][1]['sha256']='0'*64
    elif mutation=='digest':x['observations'][0]['sha256']='invalid'
    elif mutation=='extra':x['observations'][0]['path']='private'
    elif mutation=='type':x['observations'][0]['index']=False
    else:x['observations'][0][mutation]^=1
    try: ref.make_header(x)
    except ValueError: pass
    else: raise AssertionError(mutation)
patch=(p/'release-exact-open-profile.patch').read_text()
added='\n'.join(x[1:] for x in patch.splitlines() if x.startswith('+') and not x.startswith('+++'))
digest_code=added[added.index('struct open_digest_sha256'):added.index('    /* Separate independently exact profiles')]
gate=added[added.index('    if (wcsicmp(name,L"X2.EXE")'):] if '    if (wcsicmp(name,L"X2.EXE")' in added else added[added.index('    if (wcsicmp(name, L"X2.EXE")'):]
# Unified context includes unchanged C lines needed by exact Open predicate.
post='\n'.join(l[1:] for l in patch.splitlines() if l.startswith(('+',' ')) and not l.startswith('+++'))
start=post.index('    if (wcsicmp(name, L"X2.EXE")')
first=post[start:post.index('    /* Only the actual observed',start)] if '    /* Only the actual observed' in post[start:] else gate[:gate.index('    interactive')]
# Exact predicate has unchanged first two lines in context, so reconstruct
# by extracting postimage from its hunk.
a=post.index('    interactive = !legacy && This->dlg_type == ITEMDLG_TYPE_OPEN')
b=post.index('enabled[0] == L\'1\' && open_digest_matches(This);',a)+len('enabled[0] == L\'1\' && open_digest_matches(This);')
open_gate=post[a:b]
prior=(p/'interactive-new-save.patch').read_text()
prior_post='\n'.join(l[1:] for l in prior.splitlines() if l.startswith(('+',' ')) and not l.startswith('+++'))
save_gate=prior_post[prior_post.index('    interactive_save = saving && !legacy'):prior_post.index('    interactive = interactive || interactive_save;')]
finish='    if (!interactive_save && !interactive) return E_NOTIMPL;'
assert finish in added
harness=r'''
#include <wchar.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>
typedef wchar_t WCHAR;
typedef int BOOL;
typedef unsigned UINT;
#define TRUE 1
#define FALSE 0
#define ARRAY_SIZE(x) (sizeof(x)/sizeof((x)[0]))
#define wcsicmp wcscasecmp
#define FOS_DONTADDTORECENT 0x02000000
#define FOS_ALLOWMULTISELECT 0x200
#define FOS_NOREADONLYRETURN 0x8000
#define FOS_PATHMUSTEXIST 0x800
#define E_NOTIMPL 0
#define ITEMDLG_TYPE_OPEN 0
#define list_empty(p) (!*(p))
static unsigned flags=63;
static unsigned GetEnvironmentVariableW(const WCHAR *name,WCHAR *dst,unsigned size) {
    unsigned bit=!wcscmp(name,L"WINE_MAC_FILE_DIALOG_RELEASE_PCB_ONLY")?1:
      !wcscmp(name,L"WINE_MAC_FILE_DIALOG_INTERACTIVE_PCB_SAVE")?2:
      !wcscmp(name,L"WINE_MAC_FILE_DIALOG_INTERACTIVE_SAVE")?4:
      !wcscmp(name,L"WINE_MAC_FILE_DIALOG_SAVE")?8:
      !wcscmp(name,L"WINE_MAC_FILE_DIALOG_RELEASE_OPEN_EXACT")?16:
      !wcscmp(name,L"WINE_MAC_FILE_DIALOG_INTERACTIVE")?32:0;
    if ((flags&bit)&&size>1) {dst[0]=L'1';dst[1]=0;return 1;} return 0;
}
static const WCHAR *PathFindExtensionW(const WCHAR *p) {const WCHAR *q=wcsrchr(p,L'.');return q?q:L"";}
typedef struct {const WCHAR *pszSpec;} Filter;
typedef struct {unsigned filetypeindex,options,filterspec_count,dlg_type; int psi_setfolder,psi_defaultfolder,cctrls,
    hmenu_opendropdown,custom_cancelbutton,custom_filenamelabel,native_stock_required;
    const WCHAR *default_ext,*set_filename; Filter *filterspecs;} FileDialogImpl;
'''+header+digest_code+r'''
static int accept(const WCHAR *name,int legacy,int saving,unsigned count,unsigned sinks,FileDialogImpl *This) {
 WCHAR enabled[4]; BOOL interactive,interactive_save;
'''+first+'\n'+open_gate+'\n'+save_gate+'\n'+finish+r'''
 return interactive ? 1 : 2;
}
int main(void) {
 Filter masks[67]={'''+','.join('{L"'+r+'"}' for r in rows)+r'''};
 FileDialogImpl d={0,0x02000200,67,0,1,1,0,0,0,0,0,NULL,NULL,masks};
 assert(accept(L"X2.EXE",0,0,67,1,&d)==1);
 assert(accept(L"x2.exe",0,0,67,1,&d)==1);
 assert(!accept(L"DXP.EXE",0,0,67,1,&d));
 assert(!accept(L"CircuitMaker.exe",0,0,67,1,&d));
 assert(!accept(L"X2.EXE",1,0,67,1,&d));
 assert(!accept(L"X2.EXE",0,0,66,1,&d));
 assert(!accept(L"X2.EXE",0,0,67,0,&d));
 assert(!accept(L"X2.EXE",0,0,67,2,&d));
 d.options|=2;assert(!accept(L"X2.EXE",0,0,67,1,&d));d.options=0x02000200;
 d.filetypeindex=1;assert(!accept(L"X2.EXE",0,0,67,1,&d));d.filetypeindex=0;
 d.psi_setfolder=0;assert(!accept(L"X2.EXE",0,0,67,1,&d));d.psi_setfolder=1;
 d.psi_defaultfolder=0;assert(!accept(L"X2.EXE",0,0,67,1,&d));d.psi_defaultfolder=1;
 d.default_ext=L"";assert(!accept(L"X2.EXE",0,0,67,1,&d));d.default_ext=NULL;
 d.set_filename=L"";assert(!accept(L"X2.EXE",0,0,67,1,&d));d.set_filename=NULL;
 d.cctrls=1;assert(!accept(L"X2.EXE",0,0,67,1,&d));d.cctrls=0;
 d.hmenu_opendropdown=1;assert(!accept(L"X2.EXE",0,0,67,1,&d));d.hmenu_opendropdown=0;
 d.custom_cancelbutton=1;assert(!accept(L"X2.EXE",0,0,67,1,&d));d.custom_cancelbutton=0;
 d.custom_filenamelabel=1;assert(!accept(L"X2.EXE",0,0,67,1,&d));d.custom_filenamelabel=0;
 d.native_stock_required=1;assert(!accept(L"X2.EXE",0,0,67,1,&d));d.native_stock_required=0;
 const WCHAR *prior=masks[15].pszSpec;
 masks[15].pszSpec=L"*.CAM;*.G??;*.DRR";assert(accept(L"X2.EXE",0,0,67,1,&d)==1);
 masks[15].pszSpec=L"*.cam;*.g?;*.drr";assert(!accept(L"X2.EXE",0,0,67,1,&d));
 masks[15].pszSpec=L"*.g??;*.cam;*.drr";assert(!accept(L"X2.EXE",0,0,67,1,&d));
 masks[15].pszSpec=L"*.cam;C:\\private";assert(!accept(L"X2.EXE",0,0,67,1,&d));
 masks[15].pszSpec=prior;
 const WCHAR *a=masks[1].pszSpec,*b=masks[2].pszSpec;
 masks[1].pszSpec=b;masks[2].pszSpec=a;assert(!accept(L"X2.EXE",0,0,67,1,&d));
 masks[1].pszSpec=a;masks[2].pszSpec=b;
 flags=63^16;assert(!accept(L"X2.EXE",0,0,67,1,&d));
 flags=63^32;assert(!accept(L"X2.EXE",0,0,67,1,&d));
 flags=16|32;assert(accept(L"X2.EXE",0,0,67,1,&d)==1);
 Filter pcb[5]={{L"*.PcbDoc"},{L"*.PCB"},{L"*.pcb"},{L"*.PcbDoc"},{L"*.PcbDoc"}};
 FileDialogImpl s={0,0x02008800,5,1,1,1,0,0,0,0,0,L"PcbDoc",L"Fixture.PcbDoc",pcb};
 flags=15;assert(accept(L"X2.EXE",0,1,5,1,&s)==2);
 assert(!accept(L"X2.EXE",0,1,4,1,&s));
 assert(!accept(L"X2.EXE",0,1,5,0,&s));
 assert(!accept(L"X2.EXE",1,1,5,1,&s));
 flags=15^1;assert(!accept(L"X2.EXE",0,1,5,1,&s));
 flags=16|32;assert(!accept(L"X2.EXE",0,1,5,1,&s));
 flags=15;assert(accept(L"X2.EXE",0,1,5,1,&s)==2);
 puts("PASS synthetic exact Open profile and independent PCB profile guards; no helper invocation");
}
'''
with tempfile.TemporaryDirectory(prefix='exact-open-test-') as temp:
    d=Path(temp);(d/'test.c').write_text(harness)
    subprocess.run(['clang','-Wall','-Wextra','-Werror',str(d/'test.c'),'-o',str(d/'test')],check=True)
    subprocess.run([str(d/'test')],check=True)
print('PASS 12 malformed reference refusals; synthetic reference never put into build')
