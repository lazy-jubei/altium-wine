#!/usr/bin/env python3
"""Exact unsigned Intel-only Mach-O debug-symbol-only derivative proof.

Apple strip -S removes STABS entries and their strings. Compare all mapped
runtime bytes, non-debug symbols, dynamic/indirect symbol references,
chained fixups, export trie, function starts/data-in-code and invariant
load commands. Do not sign or execute either file.
"""
import argparse,hashlib,struct
from pathlib import Path
ORIGINAL='ea55fff85c4279adc1d1da613f6acb58e848daf3bfd01da584afbc374d81f7b3'
DERIVATIVE='ce96d621a1768ae26a758a04f7e5805064c0eead8b7b1068dcfcd5d607a04826'
def sha(b):return hashlib.sha256(b).hexdigest()
def check(c,m):
    if not c:raise SystemExit(m)
class Image:
    def __init__(self,p):
        self.b=Path(p).read_bytes()
        b=self.b;self.h=struct.unpack_from('<8I',b)
        check(self.h[:2]==(0xfeedfacf,0x01000007),'Unexpected Mach-O architecture')
        self.end=32+self.h[5];pos=32
        self.invariant=[];self.segs={};self.sections={};self.payloads={}
        sym=dys=None
        for i in range(self.h[4]):
            cmd,n=struct.unpack_from('<II',b,pos);check(n>=8 and pos+n<=self.end,'Invalid command length')
            d=b[pos:pos+n];pos+=n
            if cmd==0x19:
                name=d[8:24].rstrip(b'\0').decode()
                vm,vsz,off,sz,maxp,initp,ns,flags=struct.unpack_from('<4Q4I',d,24)
                check(name not in self.segs and off+sz<=len(b),'Invalid segment layout')
                self.segs[name]=(vm,vsz,off,sz,maxp,initp,ns,flags)
                if name=='__LINKEDIT':
                    check(ns==0,'Unexpected linkedit sections')
                    modified=bytearray(d);modified[32:40]=modified[48:56]=b'\0'*8;self.invariant.append(bytes(modified))
                else:self.invariant.append(d)
                for j in range(ns):
                    hdr=d[72+80*j:72+80*(j+1)]
                    check(len(hdr)==80,'Malformed section')
                    key=(name,hdr[:16].rstrip(b'\0').decode())
                    addr,size,offset,align,reloff,nreloc,flags,*_=struct.unpack_from('<2Q8I',hdr,32)
                    check(nreloc==0,'Unexpected section relocation')
                    raw=b'' if flags&0xff in (1,0xc,0x12) else b[offset:offset+size]
                    if flags&0xff not in (1,0xc,0x12):check(len(raw)==size,'Invalid section extent')
                    self.sections[key]=(hdr,sha(raw))
            elif cmd==0x2:
                check(sym is None,'Duplicate symtab');sym=struct.unpack_from('<4I',d,8)
            elif cmd==0xb:
                check(dys is None,'Duplicate dysymtab');dys=struct.unpack_from('<18I',d,8)
            elif cmd in (0x80000033,0x80000034,0x26,0x29):
                # exports trie, chained fixups, function starts, data-in-code
                at,sz=struct.unpack_from('<II',d,8)
                check(cmd not in self.payloads and at+sz<=len(b),'Invalid linkedit data')
                self.payloads[cmd]=b[at:at+sz]
                self.invariant.append(d[:8])
            else:
                check(cmd!=0x1d,'Unsigned derivative expected')
                self.invariant.append(d)
        check(pos==self.end and sym and dys,'Unexpected command layout')
        symoff,nsyms,stroff,strsize=sym
        strdata=b[stroff:stroff+strsize];check(len(strdata)==strsize,'Truncated string table')
        syms=[]
        for j in range(nsyms):
            index,typ,sect,desc,val=struct.unpack_from('<IBBHQ',b,symoff+16*j)
            check(index<len(strdata),'Invalid symbol string index')
            name=strdata[index:strdata.index(0,index)]
            syms.append((name,typ,sect,desc,val))
        self.debug=[s for s in syms if s[1]&0xe0]
        self.symbols=[s for s in syms if not s[1]&0xe0]
        local,nlocal,ext,next_,undef,nundef,toc,ntoc,mod,nmod,ref,nref,ind,nind,er,ne,lr,nl=dys
        check(not any((toc,ntoc,mod,nmod,ref,nref,er,ne,lr,nl)),'Unexpected dynamic relocation/reference tables')
        check(local==0 and ext==nlocal and undef==ext+next_ and undef+nundef==len(syms),'Unexpected dynamic symbol ranges')
        self.dynamic=(tuple(s for s in syms[local:local+nlocal] if not s[1]&0xe0),
                      tuple(syms[ext:ext+next_]),tuple(syms[undef:undef+nundef]))
        self.indirect=[]
        for j in range(nind):
            k=struct.unpack_from('<I',b,ind+4*j)[0]
            if k&0xc0000000:self.indirect.append(('special',k))
            else:
                check(k<len(syms),'Invalid indirect symbol index')
                self.indirect.append(syms[k])
def main():
    p=argparse.ArgumentParser();p.add_argument('original',type=Path);p.add_argument('stripped',type=Path);a=p.parse_args()
    x,y=Image(a.original),Image(a.stripped)
    check(sha(x.b)==ORIGINAL and sha(y.b)==DERIVATIVE,'Unexpected exact artifact hash')
    check(x.h==y.h,'Invariant Mach-O header differs')
    check(x.invariant==y.invariant,'Other load commands differ')
    check(x.sections==y.sections,'Runtime mapped sections differ')
    check(x.payloads==y.payloads,'Chained fixups, exports trie, function starts or data-in-code differ')
    check(x.symbols==y.symbols and x.dynamic==y.dynamic and x.indirect==y.indirect,'Non-debug symbols/dynamic or indirect references differ')
    check(x.debug and not y.debug,'Debug symbols not exclusively removed')
    check(set(x.segs)==set(y.segs),'Segment names differ')
    for name in x.segs:
        a1,a2=x.segs[name],y.segs[name]
        if name=='__LINKEDIT':
            check(all(a1[i]==a2[i] for i in (0,2,4,5,6,7)),'Non-size linkedit metadata differs')
        else:
            check(a1==a2,'Runtime segment layout differs')
            off,size=a1[2:4];start=x.end if off==0 else off
            if size:check(x.b[start:off+size]==y.b[start:off+size],'Runtime segment payload differs outside header')
    for token in (b'/Users/',b'/Volumes/',b'/private/tmp/',b'\\Users\\'):
        check(token not in y.b and token.decode().encode('utf-16le') not in y.b,'Absolute private path remained')
    print(f'PASS {len(x.sections)} exact runtime code/data sections; {len(x.debug)} debug STABS removed; {len(x.symbols)} nondebug, {len(x.indirect)} indirect symbols exact; fixups, exports, starts/data-in-code exact; no private path tokens')
if __name__=='__main__':main()
