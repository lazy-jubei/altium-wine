#!/usr/bin/env python3
"""Build the isolated AD x64 IFileDialog module using a matching configured
Wine 11.16 source/object tree with comdlg32 dependencies already built.
Never modifies the input trees or an installed Wine runtime."""
import argparse
import hashlib
import os
from pathlib import Path
import shlex
import subprocess

def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()

def main():
    p=argparse.ArgumentParser()
    p.add_argument('--wine-source', required=True, type=Path)
    p.add_argument('--wine-obj', required=True, type=Path)
    p.add_argument('--stock', required=True, type=Path)
    p.add_argument('--compiler-dir', required=True, type=Path)
    p.add_argument('--out', required=True, type=Path)
    p.add_argument('--headless-qa', action='store_true')
    p.add_argument('--callback-diagnostic', action='store_true')
    p.add_argument('--pcb-stock-format-diagnostic', action='store_true')
    p.add_argument('--interactive-open', action='store_true')
    p.add_argument('--legacy-diagnostic', action='store_true')
    p.add_argument('--native-save-legacy', action='store_true')
    p.add_argument('--fallback-reason', action='store_true')
    p.add_argument('--type-windowless-query', action='store_true')
    p.add_argument('--interactive-new-save', action='store_true')
    p.add_argument('--release-pcb-only', action='store_true')
    p.add_argument('--release-exact-open', action='store_true')
    p.add_argument('--release-open-only', action='store_true')
    p.add_argument('--review-pcb-new-save', action='store_true')
    p.add_argument('--rebuild-missing-stock-inputs', action='store_true')
    a=p.parse_args()
    if a.review_pcb_new_save and (a.release_open_only or not a.release_exact_open or a.rebuild_missing_stock_inputs):
        raise SystemExit('Private PCB new-Save review requires exact Open base, separate from package/rebuild paths')
    if a.rebuild_missing_stock_inputs and not a.release_open_only:
        raise SystemExit('Disposable stock prerequisite rebuild is limited to reviewed Open-only build')
    src,obj,stock,out=[getattr(a,k).resolve() for k in ('wine_source','wine_obj','stock','out')]
    here=Path(__file__).resolve().parent
    source=src/'dlls/comdlg32/itemdlg.c'
    if sha(source)!='ec781b9e441d4408e56968badf075b131e9076f9696311db380c84779bc84403':
        raise SystemExit('Unexpected Wine itemdlg source; rebase and review')
    if sha(stock)!='2ea443c0e6d87365a5c20f7ce8f31644441e8914a06d3a4fd453e9256741193f':
        raise SystemExit('Unexpected installed stock Wine comdlg32; review before rebuilding')
    if out==src or out==obj or src in out.parents or obj in out.parents:
        raise SystemExit('output must not be in the input source or object tree')
    out.mkdir(parents=True,exist_ok=True)
    tree=out/'patch-tree/dlls/comdlg32'
    tree.mkdir(parents=True,exist_ok=True)
    target=tree/'itemdlg.c'
    target.write_bytes(source.read_bytes())
    if a.callback_diagnostic and (a.headless_qa or a.interactive_open):
        raise SystemExit('Callback diagnostic preserves the stock modal dialog; cannot be headless')
    patch=here/'callback-diagnostic.patch' if a.callback_diagnostic else here.parents[1]/'patches/0069-comdlg32-ad-native-local-picker.patch'
    subprocess.run(['patch','-p1','-i',str(patch)],cwd=out/'patch-tree',check=True)
    if a.pcb_stock_format_diagnostic:
        if not a.callback_diagnostic or a.interactive_open or a.headless_qa:
            raise SystemExit('PCB format diagnostic must remain stock-only')
        subprocess.run(['patch','-p1','-i',str(here/'pcb-stock-format-diagnostic.patch')],cwd=out/'patch-tree',check=True)
    if a.legacy_diagnostic:
        if not a.callback_diagnostic:
            raise SystemExit('Legacy diagnostic must use the stock callback diagnostic')
        legacy=src/'dlls/comdlg32/filedlg.c'
        if sha(legacy)!='5cdb0013c5cf760465d5c1f78ffbc7c1b5ca34eb194a9dffa287d4e348223043':
            raise SystemExit('Unexpected Wine legacy file dialog source')
        (tree/'filedlg.c').write_bytes(legacy.read_bytes())
        subprocess.run(['patch','-p1','-i',str(here/'legacy-callback-diagnostic.patch')],cwd=out/'patch-tree',check=True)
    if a.interactive_open:
        subprocess.run(['patch','-p1','-i',str(here/'interactive-open.patch')],cwd=out/'patch-tree',check=True)
    if a.native_save_legacy:
        if not a.interactive_open or a.callback_diagnostic:
            raise SystemExit('Native save/legacy prototype requires the interactive source base')
        legacy=src/'dlls/comdlg32/filedlg.c'
        if sha(legacy)!='5cdb0013c5cf760465d5c1f78ffbc7c1b5ca34eb194a9dffa287d4e348223043':
            raise SystemExit('Unexpected Wine legacy file dialog source')
        (tree/'filedlg.c').write_bytes(legacy.read_bytes())
        subprocess.run(['patch','-p1','-i',str(here/'save-legacy.patch')],cwd=out/'patch-tree',check=True)
    if a.fallback_reason:
        if not a.native_save_legacy or a.callback_diagnostic:
            raise SystemExit('Fallback reason trace requires exact combined native prototype')
        subprocess.run(['patch','-p1','-i',str(here/'fallback-reason.patch')],cwd=out/'patch-tree',check=True)
    if a.type_windowless_query:
        if not a.fallback_reason:
            raise SystemExit('Windowless query candidate requires existing fallback trace')
        subprocess.run(['patch','-p1','-i',str(here/'type-windowless-query.patch')],cwd=out/'patch-tree',check=True)
    if a.interactive_new_save:
        if not a.type_windowless_query:
            raise SystemExit('Interactive new-file Save requires exact verified windowless Open base')
        subprocess.run(['patch','-p1','-i',str(here/'interactive-new-save.patch')],cwd=out/'patch-tree',check=True)
    if a.release_pcb_only:
        if not a.interactive_new_save or a.headless_qa or a.callback_diagnostic or a.legacy_diagnostic or a.pcb_stock_format_diagnostic:
            raise SystemExit('Partial release PCB-only profile requires the exact clean new-Save chain, no diagnostics or headless mode')
        if sha(target) != '765cb010e09116fba0848010a7106d2bb23f473b047a20cc67dc4af57bcd59fd' or sha(tree/'filedlg.c') != '791e15d27fb88132c46931947a75bb926ad5c0cd6ed969ca7d25bb957e924195':
            raise SystemExit('Unexpected cumulative picker source; exact release profile requires new review')
        subprocess.run(['patch','-p1','--fuzz=0','-i',str(here/'release-pcb-only-profile.patch')],cwd=out/'patch-tree',check=True)
    if a.release_exact_open:
        if not a.release_pcb_only:
            raise SystemExit('Exact Open requires independent PCB-only release scope base')
        if sha(target) != '84c60290222201b9374e89cef40bd6e8d2d984fd9cd77c0c624d309b8f8ce7b2':
            raise SystemExit('Unexpected exact PCB-only prerequisite source')
        import importlib.util
        spec=importlib.util.spec_from_file_location('open_profile_reference',here/'open-profile-reference.py')
        reference=importlib.util.module_from_spec(spec)
        spec.loader.exec_module(reference)
        reference.write_header(here/'open-profile-observed-reference.json',tree/'ad-open-profile-reference.h')
        subprocess.run(['patch','-p1','--fuzz=0','-i',str(here/'release-exact-open-profile.patch')],cwd=out/'patch-tree',check=True)
    if a.release_open_only:
        if not a.release_exact_open or sha(target) != '5205c69628d95a59b21aa87cd5bb90a04f1a22dada6dbaaebdb9be94c12dc361':
            raise SystemExit('Open-only release requires exact compiled Open/PCB source prerequisite')
        subprocess.run(['patch','-p1','--fuzz=0','-i',str(here/'release-open-only-policy.patch')],cwd=out/'patch-tree',check=True)
    if a.review_pcb_new_save:
        if sha(target) != '5205c69628d95a59b21aa87cd5bb90a04f1a22dada6dbaaebdb9be94c12dc361':
            raise SystemExit('PCB new-Save review requires exact Open/PCB source prerequisite')
        subprocess.run(['patch','-p1','--fuzz=0','-i',str(here/'review-pcb-save-policy.patch')],cwd=out/'patch-tree',check=True)


    if a.headless_qa:
        s=target.read_text()
        guard='return hr == E_NOTIMPL ? create_dialog(This, hwndOwner) : hr;'
        assert s.count(guard)==1
        target.write_text(s.replace(guard,'return hr == E_NOTIMPL ? HRESULT_FROM_WIN32(ERROR_NOT_SUPPORTED) : hr;'))
        if a.native_save_legacy:
            t=tree/'filedlg.c'
            text=t.read_text()
            guard='''        if (hr != E_NOTIMPL)
        {'''
            assert text.count(guard)==2
            t.write_text(text.replace(guard, '''        if (hr == E_NOTIMPL)
        { COMDLG32_SetCommDlgExtendedError(ERROR_NOT_SUPPORTED); return FALSE; }
        if (hr != E_NOTIMPL)
        {'''))

    resource=out/'stock-comdlg32.res'
    subprocess.run(['python3',str(here/'preserve-pe-resources.py'),str(stock),'--extract',str(resource)],check=True)
    lines=(obj/'Makefile').read_text().splitlines()
    targetname='dlls/comdlg32/x86_64-windows/itemdlg.o'
    src_condition=next(l for l in lines if l.startswith(targetname+':'))
    oldsource=src_condition.split(': ',1)[1]
    oldsrc=str(Path(oldsource).parents[2])
    cc=(a.compiler_dir/'x86_64-w64-mingw32-gcc').resolve()
    env=dict(os.environ,PATH=str(cc.parent)+':'+os.environ['PATH'])
    def recipe(t):
        i=next(i for i,l in enumerate(lines) if l.startswith(t+':'))
        while not lines[i].startswith('\t'): i+=1
        s=lines[i].strip()
        while lines[i].endswith('\\'):
            i+=1;s= s[:-1]+' '+lines[i].strip()
        return shlex.split(s)
    def compile_object(name):
        args=recipe('dlls/comdlg32/x86_64-windows/'+name+'.o')
        args=[str(cc) if x=='$(x86_64_CC)' else str(out/(name+'.o')) if x=='$@' else str(tree/(name+'.c')) if x.endswith('/dlls/comdlg32/'+name+'.c') else x for x in args]
        args=[('-I'+str(obj/x[2:])) if x.startswith('-I') and not x.startswith('-I/') else x.replace(oldsrc,str(src)) for x in args]
        args=[x for x in args if x!='$(x86_64_CFLAGS)']+['-g','-O2']
        subprocess.run(args,check=True,cwd=out,env=env)
    compile_object('itemdlg')
    if a.legacy_diagnostic or a.native_save_legacy:
        compile_object('filedlg')
    args=recipe('dlls/comdlg32/x86_64-windows/comdlg32.dll')
    link=[];resource_done=False
    for x in args:
        if x=='tools/winegcc/winegcc':link.append(str(obj/x))
        elif x=='$@':link.append(str(out/'comdlg32.dll'))
        elif x=='.':link.append(str(obj))
        elif x.endswith('/itemdlg.o'):link.append(str(out/'itemdlg.o'))
        elif (a.legacy_diagnostic or a.native_save_legacy) and x.endswith('/filedlg.o'):link.append(str(out/'filedlg.o'))
        elif x=='$(x86_64_LDFLAGS)':link.extend(['--no-default-config','-fms-hotpatch','-Wl,-debug:dwarf','-Wl,--build-id'])
        elif x.startswith('dlls/comdlg32/') and x.endswith('.res'):
            if not resource_done:
                link.append(str(resource));resource_done=True
        elif x.startswith(('dlls/','libs/')):
            dependency=obj/x
            if a.rebuild_missing_stock_inputs and not dependency.is_file():
                local=out/'stock-link-inputs'
                local.mkdir(exist_ok=True)
                dependency=local/Path(x).name
                if x in ['dlls/comdlg32/x86_64-windows/'+n+'.o' for n in
                         ('cdlg32','colordlg','filedlg31','filedlgbrowser','finddlg','fontdlg','printdlg')]:
                    stock_args=[str(cc) if y=='$(x86_64_CC)' else str(dependency) if y=='$@' else
                                ('-I'+str(obj/y[2:])) if y.startswith('-I') and not y.startswith('-I/') else
                                y.replace(oldsrc,str(src)) for y in recipe(x) if y!='$(x86_64_CFLAGS)']+['-g','-O2']
                elif x in ('dlls/shell32/x86_64-windows/libshell32.a','dlls/comctl32/x86_64-windows/libcomctl32.a',
                           'dlls/winspool.drv/x86_64-windows/libwinspool.a'):
                    stock_args=[str(obj/y) if y=='tools/winebuild/winebuild' else str(dependency) if y=='$@'
                                else y.replace(oldsrc,str(src)) for y in recipe(x)]
                else:
                    raise SystemExit('Missing unreviewed stock dependency: '+x)
                subprocess.run(stock_args,check=True,cwd=out,env=env)
            link.append(str(dependency))
        else:link.append(x.replace(oldsrc,str(src)))
    assert resource_done
    subprocess.run(link,check=True,cwd=out,env=env)
    subprocess.run(['python3',str(here/'preserve-pe-resources.py'),str(stock),'--compare',str(out/'comdlg32.dll')],check=True)
    print(sha(out/'comdlg32.dll'),out/'comdlg32.dll')

if __name__=='__main__':main()
