#!/usr/bin/env python3
"""Verify a debug-only PE derivative; exact original, exact retained mapped bytes."""
import argparse, hashlib, struct, subprocess
from pathlib import Path

ORIGINAL='c9df233d2ed1de0564b15cfeb297e524ac568bd0112617ce78e8cdca03898ef6'
DERIVATIVE='8971897838043d60d4ddbb8b90cdd72aeef7f8a758e22ffcfe34855ee7ed57f9'
def sha(b): return hashlib.sha256(b).hexdigest()
def check(cond, msg):
    if not cond: raise SystemExit(msg)
class PE:
    def __init__(self, path):
        self.b=Path(path).read_bytes(); b=self.b
        self.pe=struct.unpack_from('<I',b,0x3c)[0]
        check(b[self.pe:self.pe+4]==b'PE\0\0','not PE')
        self.coff=struct.unpack_from('<HHIIIHH',b,self.pe+4)
        machine,n,stamp,sym,count,optsize,flags=self.coff
        check(machine==0x8664 and optsize==240,'not exact x64 PE32+ header')
        self.opt=b[self.pe+24:self.pe+24+optsize]
        check(struct.unpack_from('<H',self.opt)[0]==0x20b,'not PE32+')
        self.image_base=struct.unpack_from('<Q',self.opt,24)[0]
        self.align=struct.unpack_from('<I',self.opt,32)[0]
        self.image_size=struct.unpack_from('<I',self.opt,56)[0]
        self.dirs=[struct.unpack_from('<II',self.opt,112+8*i) for i in range(16)]
        strs=sym+18*count
        table=b[strs:strs+struct.unpack_from('<I',b,strs)[0]]
        self.sections={}
        offset=self.pe+24+optsize
        for i in range(n):
            hdr=b[offset+i*40:offset+(i+1)*40]
            name=hdr[:8].rstrip(b'\0').decode('ascii')
            if name.startswith('/'):
                j=int(name[1:]);name=table[j:table.index(0,j)].decode('ascii')
            vs,va,rs,raw=struct.unpack_from('<4I',hdr,8)
            check(name not in self.sections,'duplicate PE section')
            check(raw+rs<=len(b),'section exceeds file')
            self.sections[name]=(hdr,vs,va,rs,raw,b[raw:raw+rs])
    def locate(self,rva,n):
        for name,(hdr,vs,va,rs,raw,data) in self.sections.items():
            if va<=rva and rva+n<=va+rs:return name,data[rva-va:rva-va+n]
        raise SystemExit('RVA not in retained raw section')
def readobj(tool,path):
    args=['--coff-imports','--coff-exports','--coff-basereloc','--coff-load-config','--coff-debug-directory']
    out=subprocess.check_output([str(tool),*args,str(path)],text=True)
    return '\n'.join(l for l in out.splitlines() if not l.startswith('File: '))
def main():
    p=argparse.ArgumentParser()
    p.add_argument('original',type=Path);p.add_argument('stripped',type=Path)
    p.add_argument('--llvm-readobj',required=True,type=Path);a=p.parse_args()
    old,new=PE(a.original),PE(a.stripped)
    check(sha(old.b)==ORIGINAL and sha(new.b)==DERIVATIVE,'unexpected original/derivative hash')
    check(old.pe==new.pe and old.b[:old.pe+4]==new.b[:new.pe+4],'DOS/PE stub differs')
    check(all(old.coff[i]==new.coff[i] for i in (0,2,4,5,6)),'non-debug COFF fields differ')
    # Only section count, symbol table file offset, initialized data and total
    # virtual image size are allowed to shrink for six discarded debug sections.
    check(old.coff[1]-new.coff[1]==6,'unexpected section count')
    oo,no=bytearray(old.opt),bytearray(new.opt)
    for i in (8,56):oo[i:i+4]=no[i:i+4]
    check(oo==no,'non-debug optional PE header fields differ')
    check(old.dirs==new.dirs,'PE data directories changed')
    removed=set(old.sections)-set(new.sections)
    check(removed=={'.debug_abbrev','.debug_info','.debug_line','.debug_loc','.debug_ranges','.debug_str'},'unexpected sections removed')
    check(set(new.sections)=={'.text','.rdata','.data','.pdata','.eh_fram','.rsrc','.reloc'},'unexpected retained sections')
    removed_ranges=[]
    for name in sorted(removed):
        hdr,vs,va,rs,raw,data=old.sections[name]
        flags=struct.unpack_from('<I',hdr,36)[0]
        check(flags==0x42000040 and va>=new.image_size,'removed section not trailing discardable debug data')
        removed_ranges.append((va,va+max(vs,rs)))
    for name in new.sections:
        check(old.sections[name]==new.sections[name],f'Runtime section header or mapped bytes differ: {name}')
        print(f'{name}: exact {new.sections[name][3]} raw bytes SHA256 {sha(new.sections[name][5])}')
    check(new.image_size==max((va+max(vs,rs)+new.align-1)//new.align*new.align
                             for hdr,vs,va,rs,raw,data in new.sections.values()),'image size not exact retained aligned section end')
    for i,(rva,length) in enumerate(new.dirs):
        if not rva and not length:continue
        check(i!=4,'unexpected certificate table')
        check(all(not (rva<hi and lo<rva+length) for lo,hi in removed_ranges),'directory references removed debug data')
        new.locate(rva,length)
    # Check every active DIR64 relocation field is mapped and its old target
    # does not refer into any removed debug region; padding type 0 ignored.
    rva,length=new.dirs[5]; _,rel=new.locate(rva,length)
    i=count=0
    while i<len(rel):
        page,block=struct.unpack_from('<II',rel,i)
        check(block>=8 and block%2==0 and i+block<=len(rel),'malformed base relocation block')
        for j in range(i+8,i+block,2):
            ent=struct.unpack_from('<H',rel,j)[0];typ=ent>>12
            if typ==0:continue
            check(typ==10,'unexpected relocation type')
            _,raw=new.locate(page+(ent&0xfff),8)
            target=struct.unpack('<Q',raw)[0]-new.image_base
            check(all(not lo<=target<hi for lo,hi in removed_ranges),'relocation targets removed debug section')
            count+=1
        i+=block
    check(i==len(rel),'relocation table not exactly consumed')
    check(readobj(a.llvm_readobj,a.original)==readobj(a.llvm_readobj,a.stripped),'parsed PE import/export/relocation/load/debug metadata changed')
    here=Path(__file__).resolve().parent
    subprocess.run(['python3',str(here/'preserve-pe-resources.py'),str(a.original),'--compare',str(a.stripped)],check=True)
    # Strict new PE path-only scan, ASCII and UTF-16LE. Never log matching values.
    for pat in (b'/Users/',b'/private/tmp/',b'/Volumes/',b'\\Users\\'):
        check(pat not in new.b and pat.decode().encode('utf-16le') not in new.b,'private absolute path in stripped PE')
    print(f'PASS {count} exact active DIR64 relocations; seven retained raw PE sections, data directories, imports, exports, load config, resource bytes, no private path tokens')
if __name__=='__main__':main()
