#!/usr/bin/env python3
"""Compare thin x64 Mach-O runtime payload across ordinary codesign only.
Verify code/data sections, non-signing load commands and linkedit prefix;
ignore only expected signature command/blob and signature-related sizes.
"""
import argparse, hashlib, struct
from pathlib import Path
def check(cond,msg):
    if not cond: raise SystemExit(msg)
def sha(b):return hashlib.sha256(b).hexdigest()
class Mach:
    def __init__(self,p):
        self.b=Path(p).read_bytes()
        self.header=struct.unpack_from('<8I',self.b)
        check(self.header[:2]==(0xfeedfacf,0x01000007),'Not exact thin x86_64 Mach-O')
        self.load_end=32+self.header[5]
        cursor=32;self.commands=[];self.sections={};self.segments={};self.signature=None
        for i in range(self.header[4]):
            cmd,n=struct.unpack_from('<II',self.b,cursor)
            check(n>=8 and cursor+n<=self.load_end,'Malformed Mach-O command')
            data=self.b[cursor:cursor+n];cursor+=n
            if cmd==0x1d:
                check(self.signature is None and n==16,'Unexpected signature command')
                at,size=struct.unpack_from('<II',data,8);check(at+size==len(self.b),'Signature not trailing exact blob')
                self.signature=(at,size);continue
            if cmd==0x19:
                seg=data[8:24].rstrip(b'\0').decode()
                vm,vm_size,off,raw_size,maxprot,initprot,nsects,flags=struct.unpack_from('<4Q4I',data,24)
                check(seg not in self.segments and off+raw_size<=len(self.b),'Malformed Mach-O segment')
                self.segments[seg]=(vm,vm_size,off,raw_size,maxprot,initprot,nsects,flags)
                if seg=='__LINKEDIT':
                    # codesign expands the existing non-section linkedit tail.
                    check(nsects==0,'Unexpected linkedit sections')
                    x=bytearray(data)
                    x[32:40]=b'\0'*8;x[48:56]=b'\0'*8
                    self.commands.append(bytes(x))
                else:
                    self.commands.append(data)
                for j in range(nsects):
                    h=data[72+j*80:72+(j+1)*80]
                    check(len(h)==80,'Malformed section')
                    name=(seg,h[:16].rstrip(b'\0').decode())
                    addr,size,offset,align,reloff,nreloc,flags,*_=struct.unpack_from('<2Q8I',h,32)
                    if flags&0xff in (1,0xc,0x12):raw=b''
                    else:
                        check(offset+size<=len(self.b),'Section raw extent invalid')
                        raw=self.b[offset:offset+size]
                    self.sections[name]=(h,sha(raw))
            else:self.commands.append(data)
        check(cursor==self.load_end,'Unexpected load command extent')
def main():
    p=argparse.ArgumentParser()
    p.add_argument('original',type=Path);p.add_argument('signed',type=Path);a=p.parse_args()
    x,y=Mach(a.original),Mach(a.signed)
    check(y.signature is not None,'Derivative is not signed')
    check(all(x.header[i]==y.header[i] for i in (0,1,2,3,6,7)),'Mach-O invariant header mismatch')
    check(x.commands==y.commands,'Non-signature load commands differ')
    check(x.sections==y.sections,'Runtime code/data section metadata or bytes differ')
    check(set(x.segments)==set(y.segments),'Segment names differ')
    for n in x.segments:
        ax,ay=x.segments[n],y.segments[n]
        if n=='__LINKEDIT':
            check(all(ax[i]==ay[i] for i in (0,2,4,5,6,7)),'Non-signature linkedit metadata differs')
            begin=ax[2]
            end_x=x.signature[0] if x.signature else begin+ax[3]
            end_y=y.signature[0]
            bx=x.b[begin:end_x];by=y.b[begin:end_y]
            check(by.startswith(bx) and not any(by[len(bx):]),'Non-signature linkedit payload changed')
        else:
            check(ax==ay,'Runtime segment layout differed')
            off,size=ax[2:4]
            start=max(x.load_end,y.load_end) if off==0 else off
            start=max(start,off)
            if size:check(x.b[start:off+size]==y.b[start:off+size],'Runtime segment bytes differ outside expected header')
    print(f'PASS {len(x.sections)} exact Mach-O code/data section headers and bytes, invariant non-signature load commands/segments/linkedit payload')
if __name__=='__main__':main()
