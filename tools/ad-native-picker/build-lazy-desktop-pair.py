#!/usr/bin/env python3
"""Build paired exact Open fallback modules in a caller-owned scratch directory.

Use a configured matching Wine 11.16 source/object tree with all stock link
inputs built, and the exact prior reviewed Open-only itemdlg.c from the
build-module.py release-open-only chain. Never write to the source/object tree,
installed Wine or a release directory. Verify each new build before pinning.
"""
from pathlib import Path
import argparse,hashlib,os,shlex,subprocess


def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def require(ok,msg):
    if not ok: raise SystemExit(msg)
def main():
    p=argparse.ArgumentParser()
    for name in ('wine-source','wine-obj','open-itemdlg-base','stock-dir','compiler-dir','out'):
        p.add_argument('--'+name,type=Path,required=True)
    a=p.parse_args(); src,obj,base,stock,compiler,out=(getattr(a,k).resolve() for k in ('wine_source','wine_obj','open_itemdlg_base','stock_dir','compiler_dir','out'))
    here=Path(__file__).resolve().parent
    require(out not in (src,obj) and src not in out.parents and obj not in out.parents and not out.exists(),'Output must be a new separate scratch directory')
    require(sha(base)=='4a1eb37676be047d652e0ef4cfee5185a73a91bc32fa5a374c93a17b6dffb774','Unexpected prior exact Open-only source')
    shell=src/'dlls/shell32/ebrowser.c'
    require(sha(shell)=='f39e6595808f028dfe1747d11d684536ef95691e315d680931d21abb45314a47','Unexpected stock shell source')
    for n,h in [('comdlg32','2ea443c0e6d87365a5c20f7ce8f31644441e8914a06d3a4fd453e9256741193f'),('shell32','cc83ddebec22d7a2daa66ca46484d2f91c730ec13f4fa818229e8b44bf43b5ab')]:
        require(sha(stock/(n+'.dll'))==h,'Unexpected stock resource donor: '+n)
    out.mkdir(mode=0o700); patchtree=out/'patch-tree'; tree=patchtree/'dlls'; (tree/'comdlg32').mkdir(parents=True);(tree/'shell32').mkdir()
    (tree/'comdlg32/itemdlg.c').write_bytes(base.read_bytes());(tree/'shell32/ebrowser.c').write_bytes(shell.read_bytes())
    subprocess.run(['patch','-p1','--fuzz=0','-i',str(here/'review-lazy-desktop-fallback.patch')],cwd=patchtree,check=True)
    require(sha(tree/'comdlg32/itemdlg.c')=='94c33b00133491fab98dfb5e6c674e6c2a9e6bce8ebc9c5e10374bb60f54db05','unexpected patched itemdlg')
    require(sha(tree/'shell32/ebrowser.c')=='f870dfe2c1b2a63922a3c13c82381d004108799e282e06c66b8d337987609afd','unexpected patched ebrowser')
    import importlib.util
    spec=importlib.util.spec_from_file_location('reference',here/'open-profile-reference.py'); reference=importlib.util.module_from_spec(spec);spec.loader.exec_module(reference)
    reference.write_header(here/'open-profile-observed-reference.json',tree/'comdlg32/ad-open-profile-reference.h')
    lines=(obj/'Makefile').read_text().splitlines(); cc=compiler/'x86_64-w64-mingw32-gcc'; env=dict(os.environ,PATH=str(compiler)+':'+os.environ['PATH'])
    def recipe(goal):
        i=next(i for i,l in enumerate(lines) if l.startswith(goal+':'))
        while not lines[i].startswith('\t'):i+=1
        s=lines[i].strip()
        while lines[i].endswith('\\'):
            i+=1;s=s[:-1]+' '+lines[i].strip()
        return shlex.split(s)
    def compile_object(module,name,patched=False,normalize=False):
        goal=f'dlls/{module}/x86_64-windows/{name}.o'; dst=out/(name+'.o'); source=(tree if patched else src/'dlls')/module/(name+'.c')
        # Equal-length public, non-private label prefix preserves runtime layout
        # for the four __FILE__ strings in shell32. Build timestamps may differ.
        public='wine-11.16-source';require(len(str(src))>=len(public),'source prefix too short for same-length mapping');public+='_'*(len(str(src))-len(public))
        cmd=[]
        for x in recipe(goal):
            if x=='$(x86_64_CC)':cmd.append(str(cc))
            elif x=='$@':cmd.append(str(dst))
            elif x.endswith(f'/dlls/{module}/{name}.c'):cmd.append(str(source))
            elif x=='$(x86_64_CFLAGS)':cmd.extend(['-g','-O2']+([f'-fmacro-prefix-map={src}={public}'] if normalize else []))
            else:cmd.append(x)
        subprocess.run(cmd,cwd=obj,env=env,check=True)
    compile_object('comdlg32','itemdlg',True)
    compile_object('shell32','ebrowser',True)
    shell_label_names=('changenotify','iconcache','shlexec','shlfileop')
    for n in shell_label_names:compile_object('shell32',n,normalize=True)
    for module,names in [('comdlg32',('itemdlg',)),('shell32',('ebrowser',*shell_label_names))]:
        res=out/(module+'-stock.res'); raw=out/(module+'.raw.dll'); final=out/(module+'.dll')
        subprocess.run(['python3',str(here/'preserve-pe-resources.py'),str(stock/(module+'.dll')),'--extract',str(res)],check=True)
        cmd=[];used=False
        for x in recipe(f'dlls/{module}/x86_64-windows/{module}.dll'):
            if x=='$@':cmd.append(str(raw))
            elif x=='$(x86_64_LDFLAGS)':cmd.extend(['--no-default-config','-fms-hotpatch','-Wl,-debug:dwarf','-Wl,--build-id'])
            elif x.startswith(f'dlls/{module}/') and x.endswith('.res'):
                if not used:cmd.append(str(res));used=True
            elif x.startswith(f'dlls/{module}/x86_64-windows/') and Path(x).stem in names and x.endswith('.o'):cmd.append(str(out/Path(x).name))
            else:cmd.append(x)
        require(used,'stock resource donor not linked')
        subprocess.run(cmd,cwd=obj,env=env,check=True)
        subprocess.run([str(compiler/'llvm-strip'),'--strip-debug','-o',str(final),str(raw)],check=True)
        subprocess.run(['python3',str(here/'preserve-pe-resources.py'),str(stock/(module+'.dll')),'--compare',str(final)],check=True)
        print(module,'raw',sha(raw),'privacy-clean',sha(final))
    print('Review exact retained sections, exports, import/relocation metadata, resources and privacy before pinning any new hashes.')
if __name__=='__main__':main()
