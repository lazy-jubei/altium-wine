#!/usr/bin/env python3
"""Preserve the supported stock Wine comdlg32's PE resource entries when linking
a source-built comdlg32 candidate. No executable bytes are copied or changed.
Extract a standalone .res, or compare semantic resource entries."""
import argparse
from pathlib import Path
import struct

def pe_resources(path):
    data = Path(path).read_bytes()
    pe = struct.unpack_from('<I', data, 0x3c)[0]
    if data[pe:pe+4] != b'PE\0\0':
        raise ValueError("not PE")
    count = struct.unpack_from('<H', data, pe+6)[0]
    size = struct.unpack_from('<H', data, pe+20)[0]
    sections = []
    for i in range(count):
        entry = struct.unpack_from('<8sIIIIIIHHI', data, pe+24+size+40*i)
        name = entry[0].rstrip(b'\0')
        sections.append((name, entry[2], entry[3], entry[4]))
    _, base_rva, rawsize, base = next(x for x in sections if x[0] == b'.rsrc')
    def read_name(n):
        if not n & 0x80000000:
            return n
        offset = base + (n & 0x7fffffff)
        length = struct.unpack_from('<H', data, offset)[0]
        return data[offset+2:offset+2+length*2].decode('utf-16le')
    def fetch_rva(rva, length):
        for _, va, n, raw in sections:
            if va <= rva and rva+length <= va+n:
                pos = raw+rva-va
                return data[pos:pos+length]
        raise ValueError("resource data outside sections")
    result = {}
    def visit(offset, key):
        nname, nid = struct.unpack_from('<HH', data, base+offset+12)
        if len(key) >= 3:
            raise ValueError("resource hierarchy too deep")
        for i in range(nname+nid):
            n, entry = struct.unpack_from('<II', data, base+offset+16+8*i)
            k = key+(read_name(n),)
            if entry & 0x80000000:
                visit(entry & 0x7fffffff, k)
            else:
                rva, length, codepage, _ = struct.unpack_from('<IIII',data,base+entry)
                if len(k)!=3 or not isinstance(k[2],int) or k in result:
                    raise ValueError("unexpected resource hierarchy")
                result[k]=(codepage,fetch_rva(rva,length))
    visit(0,())
    return result

def encoded_id(value):
    if isinstance(value,int):
        if value>65535: raise ValueError('large resource ID')
        return struct.pack('<HH',0xffff,value)
    return value.encode('utf-16le')+b'\0\0'

def aligned(data):
    return data+b'\0'*((-len(data))%4)

def entry(type_, name, lang, payload):
    middle=aligned(encoded_id(type_)+encoded_id(name))
    header=middle+struct.pack('<IHHII',0,0 if type_==0 and name==0 else 0x30,lang,0,0)
    return aligned(struct.pack('<II',len(payload),8+len(header))+header+payload)

def res_file(resources):
    out=entry(0,0,0,b'')
    for (type_,name,lang),(codepage,payload) in resources.items():
        if codepage:
            raise ValueError(f"resource codepage {codepage} cannot be represented in .res")
        out+=entry(type_,name,lang,payload)
    return out

def main():
    p=argparse.ArgumentParser()
    p.add_argument('stock')
    g=p.add_mutually_exclusive_group(required=True)
    g.add_argument('--extract')
    g.add_argument('--compare')
    args=p.parse_args()
    stock=pe_resources(args.stock)
    if args.extract:
        Path(args.extract).write_bytes(res_file(stock))
        print(f"extracted {len(stock)} stock resources")
    else:
        other=pe_resources(args.compare)
        if stock!=other:
            changed=[key for key in stock.keys()|other.keys() if stock.get(key)!=other.get(key)]
            raise SystemExit(f"resource mismatch in {len(changed)} entries: {changed[:12]}")
        print(f"PASS identical {len(stock)} resource IDs, names, languages and bytes")

if __name__=='__main__':
    main()
