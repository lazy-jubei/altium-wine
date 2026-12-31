#!/usr/bin/env python3
"""Verify the exact next-review PEs against frozen linked raw inputs.
No private path is printed. Never patches or writes binaries.
"""
import argparse,importlib.util,struct,subprocess
from pathlib import Path
here=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('strip_check',here/'verify-open-only-strip.py'); mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
PE,sha,check=mod.PE,mod.sha,mod.check


def raw_check(raw,final,rawhash,finalhash,tool):
    a,b=PE(raw),PE(final)
    check(sha(a.b)==rawhash and sha(b.b)==finalhash,'wrong exact raw/clean candidate')
    check(a.pe==b.pe and a.b[:a.pe+4]==b.b[:b.pe+4],'DOS/PE stub changed')
    check(all(a.coff[i]==b.coff[i] for i in (0,2,4,5,6)), 'non-debug COFF fields changed')
    oo,no=bytearray(a.opt),bytearray(b.opt)
    for i in (8,56):oo[i:i+4]=no[i:i+4]
    check(oo==no and a.dirs==b.dirs,'non-debug optional PE header/directory changed')
    removed=set(a.sections)-set(b.sections)
    check(removed=={'.debug_abbrev','.debug_info','.debug_line','.debug_loc','.debug_ranges','.debug_str'},'unexpected removed debug sections')
    check(set(b.sections)=={'.text','.rdata','.data','.pdata','.eh_fram','.rsrc','.reloc'},'unexpected retained sections')
    ranges=[]
    for n in removed:
        hdr,vs,va,rs,ptr,data=a.sections[n]
        check(struct.unpack_from('<I',hdr,36)[0]==0x42000040 and va>=b.image_size,'nontrailing or non-discardable debug')
        ranges.append((va,va+max(vs,rs)))
    for n in b.sections:check(a.sections[n]==b.sections[n],'mapped bytes changed: '+n)
    check(b.image_size==max((va+max(vs,rs)+b.align-1)//b.align*b.align for hdr,vs,va,rs,ptr,data in b.sections.values()),'image size does not match retained pages')
    for i,(rva,length) in enumerate(b.dirs):
        if not (rva or length):continue
        check(i!=4 and all(not (rva<hi and lo<rva+length) for lo,hi in ranges),'directory refers to removed data')
        b.locate(rva,length)
    rva,length=b.dirs[5]; _,rel=b.locate(rva,length); i=count=0
    while i<len(rel):
        page,block=struct.unpack_from('<II',rel,i)
        check(block>=8 and block%2==0 and i+block<=len(rel),'malformed relocation block')
        for j in range(i+8,i+block,2):
            ent=struct.unpack_from('<H',rel,j)[0];typ=ent>>12
            if not typ:continue
            check(typ==10,'unexpected relocation type'); _,v=b.locate(page+(ent&0xfff),8)
            target=struct.unpack('<Q',v)[0]-b.image_base
            check(all(not lo<=target<hi for lo,hi in ranges),'relocation refers to removed data'); count+=1
        i+=block
    check(i==len(rel),'incomplete relocation table')
    check(mod.readobj(tool,raw)==mod.readobj(tool,final),'import/export/relocation/load/debug metadata changed')
    for token in (b'/Users/',b'/private/tmp/',b'/Volumes/',b'\\Users\\'):
        check(token not in b.b and token.decode().encode('utf-16le') not in b.b,'private path token in clean PE')
    print(final.name,'PASS 7 retained sections, exact',count,'active DIR64 relocations, all metadata, no private tokens')
    return b


def only_label_rewrite(old,new,source_prefix):
    a,b=PE(old),PE(new)
    check(sha(a.b)=='651f0e3983b9f16c7bb6bd5c60c19fae56351e034edbc6d139a0d209d8823dfb','unknown reviewed debug-stripped shell')
    check(a.dirs==b.dirs and a.opt==b.opt and set(a.sections)==set(b.sections),'rebuilt runtime layout changed')
    for n in a.sections:
        check(a.sections[n][:-1]==b.sections[n][:-1],'section header changed: '+n)
        if n!='.rdata':check(a.sections[n][-1]==b.sections[n][-1],'non-label mapped bytes changed: '+n)
    hdr,vs,va,rs,ptr,before=a.sections['.rdata']; after=b.sections['.rdata'][-1]; expected=bytearray(before)
    oldprefix=source_prefix.encode(); public=b'wine-11.16-source'; public+=b'_'*(len(oldprefix)-len(public)); check(len(oldprefix)==len(public),'unexpected source prefix length')
    cursor=0; count=0
    while True:
        i=before.find(oldprefix,cursor)
        if i<0:break
        end=before.index(0,i); oldlabel=before[i:end]
        replacement=public+oldlabel[len(oldprefix):].replace(b'/',b'\\')
        check(len(replacement)==len(oldlabel) and after[i:end]==replacement,'unexpected mapped source label')
        expected[i:end]=replacement;cursor=end+1;count+=1
    check(count==4,'expected four source labels')
    # Source rebuild naturally changes CodeView build record timestamp/GUID, not
    # the directory or PDB path. Mask only those exact format-defined fields.
    debug_rva,debug_size=a.dirs[6];check(debug_size==28,'unexpected debug directory')
    d=debug_rva-va;check(0<=d<=len(before)-28,'debug record outside .rdata')
    fields_a=struct.unpack_from('<IIHHIIII',before,d);fields_b=struct.unpack_from('<IIHHIIII',after,d)
    check(fields_a[0]==fields_b[0] and fields_a[2:]==fields_b[2:] and fields_a[4]==2 and fields_a[5]==25,'unexpected debug metadata changes')
    cv=fields_a[6]-va;check(before[cv:cv+4]==after[cv:cv+4]==b'RSDS' and before[cv+20:cv+25]==after[cv+20:cv+25]==b'\x01\0\0\0\0','unexpected CodeView record format')
    expected[d+4:d+8]=after[d+4:d+8];expected[cv+4:cv+20]=after[cv+4:cv+20]
    check(bytes(expected)==after,'unexpected runtime .rdata change')
    print('PASS shell32 source-label-only rebuild and format-defined timestamp/GUID; all executable, resource, unwind, relocation bytes exact')


def main():
    p=argparse.ArgumentParser()
    for n in ('raw-comdlg32','clean-comdlg32','raw-shell32','clean-shell32','previous-stripped-shell32','stock-dir','llvm-readobj'):
        p.add_argument('--'+n,type=Path,required=True)
    p.add_argument('--review-source-prefix',required=True,help='Local reviewed source prefix; never printed')
    a=p.parse_args()
    raw_check(a.raw_comdlg32,a.clean_comdlg32,'e2889347659e5fac14df2b2df3d4a481a9e4e06c044cd30da9e13b5abbf0011d','a733312ca3d837524955a4c76d4c51801af76a8fb088dd7a78e4a447ebdc85dd',a.llvm_readobj)
    raw_check(a.raw_shell32,a.clean_shell32,'7803134c55510f26d139baf1e086e2ce4aad4e35c7602a9c00e1cf8b1a429ab1','ddedf74d1c1bbccfe384521f43bc504b420dcf35bbe80be71a3f3de9a26a8d09',a.llvm_readobj)
    only_label_rewrite(a.previous_stripped_shell32,a.clean_shell32,a.review_source_prefix)
    for module,path in [('comdlg32',a.clean_comdlg32),('shell32',a.clean_shell32)]:
        subprocess.run(['python3',str(here/'preserve-pe-resources.py'),str(a.stock_dir/(module+'.dll')),'--compare',str(path)],check=True)
        args=['--coff-exports']; out=lambda f:'\n'.join(l for l in subprocess.check_output([str(a.llvm_readobj),*args,str(f)],text=True).splitlines() if not l.startswith('File: ') and not l.strip().startswith('RVA:'))
        check(out(a.stock_dir/(module+'.dll'))==out(path),'stock export ordinal/name mismatch: '+module)
    print('PASS exact stock resource and export ordinal/name manifests for both modules')
if __name__=='__main__':main()
