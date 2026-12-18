#!/usr/bin/env python3
import argparse, collections, json, struct, sys
from pathlib import Path

KEYS = {0: 'IA', 1: 'IB', 2: 'DA', 3: 'DB'}

CONSTANT_ISA_SYMBOLS = {
    '___CFConstantStringClassReference',
    '__NSConcreteGlobalBlock',
    '_OBJC_CLASS_$_NSConstantIntegerNumber',
    '_OBJC_CLASS_$_NSConstantArray',
    '_OBJC_CLASS_$_NSConstantDictionary',
}
CONSTANT_ISA_SECTIONS = {
    '__DATA_CONST.__cfstring', '__DATA_CONST.__const',
    '__DATA_CONST.__objc_intobj', '__DATA_CONST.__objc_arrayobj',
    '__DATA_CONST.__objc_dictobj',
}

def slices(data):
    if data[:4] == b'\xca\xfe\xba\xbe':
        n = struct.unpack('>I', data[4:8])[0]
        for i in range(n):
            ct, cs, off, sz, al = struct.unpack('>IIIII', data[8+i*20:28+i*20])
            yield ('arm64e' if cs & 2 else 'arm64'), off, sz, cs
    else:
        yield 'thin', 0, len(data), 0

class Slice:
    def __init__(self, data, base, arch):
        self.d, self.base, self.arch = data, base, arch
        self.segs, self.sections, self.dylibs = [], {}, []
        self.chained = self.dyld_info = None
        self.symtab = None
        self.uuid = None
        ncmds = struct.unpack_from('<I', data, base+16)[0]
        p = base + 32
        for _ in range(ncmds):
            cmd, cmdsize = struct.unpack_from('<II', data, p)
            raw = data[p:p+cmdsize]
            if cmd == 0x19:
                name = raw[8:24].split(b'\0')[0].decode()
                vmaddr, vmsize, fileoff, filesize = struct.unpack_from('<QQQQ', raw, 24)
                nsects = struct.unpack_from('<I', raw, 64)[0]
                self.segs.append(dict(name=name, vmaddr=vmaddr, vmsize=vmsize,
                                      fileoff=fileoff, filesize=filesize))
                sp = p + 72
                for _ in range(nsects):
                    sect = data[sp:sp+16].split(b'\0')[0].decode()
                    seg = data[sp+16:sp+32].split(b'\0')[0].decode()
                    addr, size, offset = struct.unpack_from('<QQI', data, sp+32)
                    self.sections[f'{seg}.{sect}'] = dict(seg=seg, sect=sect, addr=addr,
                                                          size=size, offset=offset)
                    sp += 80
            elif cmd in (0xc, 0x80000018, 0x8000001f, 0x80000028, 0x20, 0x21):
                noff = struct.unpack_from('<I', raw, 8)[0]
                self.dylibs.append(raw[noff:].split(b'\0')[0].decode('utf-8', 'replace'))
            elif cmd == 0x80000034:
                self.chained = struct.unpack_from('<II', raw, 8)
            elif cmd in (0x22, 0x80000022):
                self.dyld_info = struct.unpack_from('<10I', raw, 8)
            elif cmd == 0x2:
                self.symtab = struct.unpack_from('<IIII', raw, 8)
            elif cmd == 0x1b:
                self.uuid = raw[8:24].hex()
            p += cmdsize

    def va2off(self, va):
        va &= 0x0000ffffffffffff
        for s in self.segs:
            if s['vmaddr'] <= va < s['vmaddr'] + max(s['vmsize'], s['filesize']):
                return self.base + s['fileoff'] + (va - s['vmaddr'])
        return None

    def u64va(self, va):
        o = self.va2off(va)
        return struct.unpack_from('<Q', self.d, o)[0] if o is not None else None

    def section_of(self, va):
        for name, s in self.sections.items():
            if s['addr'] <= va < s['addr'] + s['size']:
                return name, va - s['addr']
        for s in self.segs:
            if s['vmaddr'] <= va < s['vmaddr'] + s['vmsize']:
                return s['name'], va - s['vmaddr']
        return None, None

    def symbols_by_addr(self):
        out = {}
        if not self.symtab:
            return out
        symoff, nsyms, stroff, strsize = self.symtab
        for i in range(nsyms):
            n_strx, n_type, n_sect, n_desc, n_value = struct.unpack_from(
                '<IBBhQ', self.d, self.base+symoff+i*16)
            if n_strx and n_value:
                name = self.d[self.base+stroff+n_strx:].split(b'\0')[0].decode('utf-8', 'replace')
                out.setdefault(n_value, name)
        return out

def decode(raw, ptr_fmt=1):
    """Decode one chained/threaded pointer word (arm64e formats)."""
    auth, bind = bool(raw >> 63), bool((raw >> 62) & 1)
    nxt = (raw >> 51) & 0x7ff
    out = dict(raw=raw, auth=auth, bind=bind, next=nxt)
    if ptr_fmt == 6:
        out.update(kind='bind' if bind else 'rebase',
                   ordinal=raw & 0xffff if bind else None,
                   target=(raw & ((1 << 36) - 1)) if not bind else None)
        return out
    if auth:
        out.update(kind='authbind' if bind else 'authrebase',
                   diversity=(raw >> 32) & 0xffff, addrDiv=(raw >> 48) & 1,
                   key=(raw >> 49) & 3)
        if bind:
            out['ordinal'] = raw & (0xffffff if ptr_fmt == 12 else 0xffff)
        else:
            out['target'] = raw & 0xffffffff
    elif bind:
        out['kind'] = 'bind'
        if ptr_fmt == 12:
            out['ordinal'] = raw & 0xffffff
            add = (raw >> 24) & 0xff
            out['addend'] = add - 256 if add & 0x80 else add
        else:
            out['ordinal'] = raw & 0xffff
            add = (raw >> 32) & 0x7ffff
            out['addend'] = add - (1 << 19) if add & (1 << 18) else add
    else:
        out['kind'] = 'rebase'
        out['target'] = (raw & ((1 << 43) - 1)) | (((raw >> 43) & 0xff) << 56)
    return out

def uleb(d, p):
    r = s = 0
    while True:
        b = d[p]; p += 1
        r |= (b & 0x7f) << s; s += 7
        if not b & 0x80:
            return r, p

def sleb(d, p):
    r = s = 0
    while True:
        b = d[p]; p += 1
        r |= (b & 0x7f) << s; s += 7
        if not b & 0x80:
            if b & 0x40:
                r -= 1 << s
            return r, p

class Census:
    def __init__(self, path, arch_want='arm64e'):
        self.path = str(path)
        data = Path(path).read_bytes()
        self.data = data
        self.slots = []
        self.slice_info = []
        for arch, base, sz, subtype in slices(data):
            if arch_want and arch != arch_want:
                continue
            sl = Slice(data, base, arch)
            self.slice_info.append(dict(arch=arch, subtype=hex(subtype), uuid=sl.uuid,
                                        chained=bool(sl.chained),
                                        dyld_info=bool(sl.dyld_info)))
            self.labels = self._semantic_labels(sl)
            self.sym_by_addr = sl.symbols_by_addr()
            if sl.chained:
                self._walk_chained(sl)
            if sl.dyld_info:
                self._walk_dyld_info(sl)
            for s in self.slots:
                if s.get('_sl') is sl:
                    s.pop('_sl')
                    s['section'], _ = sl.section_of(s['addr'])
                    s['category'] = self._category(sl, s['addr'])

                    if s.get('symbol') in CONSTANT_ISA_SYMBOLS and \
                            s['section'] in CONSTANT_ISA_SECTIONS and \
                            s['category'] != 'cfstring.isa':
                        s['category'] = 'constant_object.isa'

            isa_addrs = {s['addr'] for s in self.slots
                         if s['category'] == 'constant_object.isa'
                         and s.get('section') == '__DATA_CONST.__const'}
            for s in self.slots:
                if s.get('section') == '__DATA_CONST.__const' and \
                        s['category'] != 'constant_object.isa':
                    if s['addr'] - 16 in isa_addrs:
                        s['category'] = 'block_literal.invoke'
                    elif s['addr'] - 24 in isa_addrs:
                        s['category'] = 'block_literal.descriptor'
                    else:
                        s['category'] = 'block_descriptor.field'
                    if not s['bind'] and s.get('target') is not None:
                        tsec, _ = sl.section_of(s['target'])
                        s['target_section'] = tsec
                        s['target_symbol'] = self.sym_by_addr.get(s['target'])
            self.slots.sort(key=lambda s: s['addr'])

    def _ptr_target(self, sl, va):
        raw = sl.u64va(va)
        if raw is None:
            return None
        dec = decode(raw, 12 if sl.chained else 1)
        return dec.get('target')

    def _semantic_labels(self, sl):
        labels = {}

        def lab(va, name):
            if va is not None:
                labels.setdefault(va, name)

        def class_labels(cva, what):
            if cva is None or sl.va2off(cva) is None:
                return None
            for off, nm in ((0, 'isa'), (8, 'superclass'), (16, 'cache'),
                            (24, 'vtable'), (32, 'data_ro')):
                lab(cva+off, f'{what}.{nm}')
            return self._ptr_target(sl, cva)

        def ro_labels(cva):
            data = self._ptr_target(sl, cva+32)
            if data is None:
                return
            ro = data & ~7
            if sl.va2off(ro) is None:
                return
            for off, nm in ((16, 'ivar_layout'), (24, 'name'), (32, 'base_methods'),
                            (40, 'base_protocols'), (48, 'ivars'), (56, 'weak_layout'),
                            (64, 'base_properties')):
                lab(ro+off, f'class_ro.{nm}')
            ivars = self._ptr_target(sl, ro+48)
            if ivars and sl.va2off(ivars) is not None:
                entsize, count = struct.unpack_from('<II', sl.d, sl.va2off(ivars))
                if 0 < entsize <= 64 and count < 10000:
                    for i in range(count):
                        for off, nm in ((0, 'offset'), (8, 'name'), (16, 'type')):
                            lab(ivars+8+i*entsize+off, f'ivar.{nm}')
            props = self._ptr_target(sl, ro+64)
            if props and sl.va2off(props) is not None:
                entsize, count = struct.unpack_from('<II', sl.d, sl.va2off(props))
                if 0 < entsize <= 64 and count < 10000:
                    for i in range(count):
                        lab(props+8+i*entsize, 'property.name')
                        lab(props+8+i*entsize+8, 'property.attributes')
            protos = self._ptr_target(sl, ro+40)
            if protos and sl.va2off(protos) is not None:
                count = sl.u64va(protos) or 0
                if count < 1000:
                    for i in range(count):
                        lab(protos+8+i*8, 'protocol_list.entry')
                        pva = self._ptr_target(sl, protos+8+i*8)
                        self._protocol_labels(sl, labels, pva)

        sec = sl.sections.get('__DATA_CONST.__objc_classlist')
        if sec:
            for i in range(sec['size']//8):
                cva = self._ptr_target(sl, sec['addr']+i*8)
                lab(sec['addr']+i*8, 'classlist.entry')
                meta = class_labels(cva, 'class')
                class_labels(meta, 'metaclass')
                if cva:
                    ro_labels(cva)
                if meta:
                    ro_labels(meta)
        sec = sl.sections.get('__DATA_CONST.__objc_protolist')
        if sec:
            for i in range(sec['size']//8):
                lab(sec['addr']+i*8, 'protolist.entry')
                self._protocol_labels(sl, labels, self._ptr_target(sl, sec['addr']+i*8))
        sec = sl.sections.get('__DATA_CONST.__objc_catlist')
        if sec:
            for i in range(sec['size']//8):
                lab(sec['addr']+i*8, 'catlist.entry')
                cva = self._ptr_target(sl, sec['addr']+i*8)
                if cva and sl.va2off(cva) is not None:
                    for off, nm in ((0, 'name'), (8, 'cls'), (16, 'instance_methods'),
                                    (24, 'class_methods'), (32, 'protocols'),
                                    (40, 'instance_properties'), (48, 'class_properties')):
                        lab(cva+off, f'category.{nm}')
        return labels

    def _protocol_labels(self, sl, labels, pva):
        if not pva or sl.va2off(pva) is None:
            return
        for off, nm in ((0, 'isa'), (8, 'name'), (16, 'protocols'),
                        (24, 'instance_methods'), (32, 'class_methods'),
                        (40, 'optional_instance_methods'), (48, 'optional_class_methods'),
                        (56, 'instance_properties'), (72, 'extended_method_types'),
                        (80, 'demangled_name'), (88, 'class_properties')):
            labels.setdefault(pva+off, f'protocol.{nm}')

    def _category(self, sl, addr):
        if addr in self.labels:
            return self.labels[addr]
        sec, off = sl.section_of(addr)
        if sec is None:
            return 'unknown'
        sect = sec.split('.', 1)[1] if '.' in sec else sec
        if sect == '__cfstring':
            return {0: 'cfstring.isa', 16: 'cfstring.cstr'}.get(off % 32, 'cfstring.other')
        if sect in ('__objc_selrefs', '__objc_classrefs', '__objc_superrefs',
                    '__objc_protorefs'):
            return sect[7:] + '.entry'
        if sect == '__objc_ivar':
            return 'ivar_offset_ptr'
        if sect == '__objc_data':
            return 'objc_data.other'
        if sect == '__objc_const':
            return 'objc_const.other'
        if sect == '__const' and sec.startswith('__DATA_CONST'):
            return {0: 'const_block.isa', 16: 'const_block.invoke',
                    24: 'const_block.descriptor'}.get(off % 32, 'data_const.other')
        if sect in ('__objc_intobj', '__objc_arrayobj', '__objc_dictobj',
                    '__objc_arraydata'):
            return sect[7:] + '.field'
        return sect

    def _walk_chained(self, sl):
        data, base = self.data, sl.base
        co, csize = sl.chained
        ver, starts_off, imports_off, symbols_off, imp_count, imp_fmt, sym_fmt = \
            struct.unpack_from('<IIIIIII', data, base+co)
        imports = []
        for i in range(imp_count):
            if imp_fmt == 2:
                v, add = struct.unpack_from('<Ii', data, base+co+imports_off+i*8)
            else:
                v = struct.unpack_from('<I', data, base+co+imports_off+i*4)[0]
                add = 0
            name_off = (v >> 9) & 0x7fffff
            name = data[base+co+symbols_off+name_off:].split(b'\0')[0].decode('utf-8', 'replace')
            imports.append(dict(lib=v & 0xff, weak=(v >> 8) & 1, name=name, addend=add))
        so = base + co + starts_off
        seg_count = struct.unpack_from('<I', data, so)[0]
        seg_offs = struct.unpack_from(f'<{seg_count}I', data, so+4)
        for si, o in enumerate(seg_offs):
            if o == 0 or si >= len(sl.segs):
                continue
            size, page_size, ptr_fmt = struct.unpack_from('<IHH', data, so+o)
            seg_off, max_valid, page_count = struct.unpack_from('<QIH', data, so+o+8)
            page_starts = struct.unpack_from(f'<{page_count}H', data, so+o+22)
            seg = sl.segs[si]
            for pi, start in enumerate(page_starts):
                if start == 0xffff:
                    continue
                starts = [start]
                if start & 0x8000:
                    idx = start & 0x7fff
                    starts = []
                    while True:
                        v = struct.unpack_from('<H', data, so+o+22+page_count*2+idx*2)[0]
                        idx += 1
                        if v == 0xffff:
                            break
                        starts.append(v & 0x7fff)
                        if not v & 0x8000:
                            break
                for st in starts:
                    addr = seg['vmaddr'] + pi*page_size + st
                    self._walk_chain(sl, addr, ptr_fmt, imports,
                                     seg['vmaddr'] + (pi+1)*page_size)

    def _walk_chain(self, sl, addr, ptr_fmt, imports, page_end):
        seen = 0
        while addr < page_end and seen < 100000:
            raw = sl.u64va(addr)
            if raw is None:
                break
            dec = decode(raw, ptr_fmt)
            slot = dict(_sl=sl, addr=addr, source='chained', ptr_fmt=ptr_fmt, **dec)
            if dec['bind'] and imports and dec.get('ordinal') is not None \
                    and dec['ordinal'] < len(imports):
                imp = imports[dec['ordinal']]
                slot['symbol'] = imp['name']
                slot['lib'] = imp['lib']
                slot['weak'] = imp['weak']
                if imp.get('addend'):
                    slot['addend'] = imp['addend']
            self.slots.append(slot)
            if dec['next'] == 0:
                break
            addr += dec['next'] * 8
            seen += 1

    def _walk_dyld_info(self, sl):
        info = sl.dyld_info
        streams = [('rebase', info[0], info[1]), ('bind', info[2], info[3]),
                   ('weak_bind', info[4], info[5]), ('lazy_bind', info[6], info[7])]
        for name, off, size in streams:
            if size:
                self._opcode_stream(sl, name, self.data[sl.base+off:sl.base+off+size])

    def _opcode_stream(self, sl, stream, buf):
        p, end = 0, len(buf)
        seg_index, seg_offset, typ = 0, 0, 1
        lib_ordinal, symbol, addend, weak = 0, None, 0, False
        ordinal_table = []
        threaded = False
        while p < end:
            byte = buf[p]; p += 1
            opcode, imm = byte & 0xf0, byte & 0x0f
            if stream == 'rebase':
                if opcode == 0x00:
                    break
                elif opcode == 0x10:
                    typ = imm
                elif opcode == 0x20:
                    seg_index = imm; seg_offset, p = uleb(buf, p)
                elif opcode == 0x30:
                    v, p = uleb(buf, p); seg_offset += v
                elif opcode == 0x40:
                    seg_offset += imm * 8
                elif opcode in (0x50, 0x60, 0x70, 0x80):
                    if opcode == 0x50:
                        count, skip = imm, 0
                    elif opcode == 0x60:
                        count, p = uleb(buf, p); skip = 0
                    elif opcode == 0x70:
                        count, skip = 1, 0
                        v, p = uleb(buf, p)
                        self._plain_slot(sl, stream, seg_index, seg_offset, typ)
                        seg_offset += v + 8
                        continue
                    else:
                        count, p = uleb(buf, p); skip, p = uleb(buf, p)
                    for _ in range(count):
                        self._plain_slot(sl, stream, seg_index, seg_offset, typ)
                        seg_offset += skip + 8
                continue

            if opcode == 0x00:
                break
            elif opcode == 0x10:
                lib_ordinal = imm
            elif opcode == 0x20:
                lib_ordinal, p = uleb(buf, p)
            elif opcode == 0x30:
                lib_ordinal = imm - 16 if imm else 0
            elif opcode == 0x40:
                e = buf.index(b'\0', p)
                symbol = buf[p:e].decode('utf-8', 'replace'); p = e + 1
                weak = bool(imm & 1)
            elif opcode == 0x50:
                typ = imm
            elif opcode == 0x60:
                addend, p = sleb(buf, p)
            elif opcode == 0x70:
                seg_index = imm; seg_offset, p = uleb(buf, p)
            elif opcode == 0x80:
                v, p = uleb(buf, p); seg_offset += v
            elif opcode == 0xd0:
                if imm == 0:
                    size, p = uleb(buf, p)
                    ordinal_table = [None] * size
                    threaded = True
                elif imm == 1:
                    seg = sl.segs[seg_index]
                    addr = seg['vmaddr'] + seg_offset
                    imports = [dict(lib=(t[0] if t else 0), weak=0,
                                    name=(t[1] if t else '?'), addend=(t[2] if t else 0))
                               for t in ordinal_table]
                    self._walk_chain(sl, addr, 1, imports,
                                     seg['vmaddr'] + seg['vmsize'])
                    for s in self.slots:
                        if s.get('source') == 'chained' and 'stream' not in s:
                            s['source'] = 'threaded'
                continue
            elif opcode in (0x90, 0xa0, 0xb0, 0xc0):
                if threaded and seg_index == 0 and seg_offset == 0 and \
                        stream == 'bind' and None in ordinal_table:

                    idx = ordinal_table.index(None)
                    ordinal_table[idx] = (lib_ordinal, symbol, addend)
                else:
                    count, skip = 1, 0
                    if opcode == 0xc0:
                        count, p = uleb(buf, p); skip, p = uleb(buf, p)
                    for _ in range(count):
                        self._plain_slot(sl, stream, seg_index, seg_offset, typ,
                                         symbol=symbol, lib=lib_ordinal,
                                         addend=addend, weak=weak)
                        seg_offset += skip + 8
                    if opcode == 0xa0:
                        v, p = uleb(buf, p); seg_offset += v
                    elif opcode == 0xb0:
                        seg_offset += imm * 8
                    continue
                if opcode == 0xa0:
                    v, p = uleb(buf, p); seg_offset += v
                elif opcode == 0xb0:
                    seg_offset += imm * 8

    def _plain_slot(self, sl, stream, seg_index, seg_offset, typ,
                    symbol=None, lib=None, addend=0, weak=False):
        seg = sl.segs[seg_index]
        addr = seg['vmaddr'] + seg_offset
        raw = sl.u64va(addr)
        if raw is None:
            return

        dec = decode(raw, 1)
        slot = dict(_sl=sl, addr=addr, source=stream, **dec)
        if stream == 'rebase':
            slot['kind'] = dec['kind']
        else:
            slot['symbol'] = symbol
            slot['lib'] = lib
            slot['weak'] = weak
            if addend:
                slot['addend'] = addend
        self.slots.append(slot)

    def group_counts(self):
        groups = collections.Counter()
        for s in self.slots:
            key = (s['category'], s['kind'],
                   s.get('diversity'), s.get('key'), s.get('addrDiv'))
            groups[key] += 1
        return groups

    def summary(self):
        lines = [f'{self.path}']
        for info in self.slice_info:
            lines.append(f"  slice {info['arch']} subtype={info['subtype']} "
                         f"uuid={info['uuid']} chained={info['chained']} "
                         f"dyld_info={info['dyld_info']}")
        lines.append(f'  total fixup slots: {len(self.slots)}')
        for (cat, kind, div, key, addrdiv), n in sorted(self.group_counts().items()):
            extra = ''
            if div is not None:
                extra = f' div=0x{div:04x} key={KEYS.get(key)} addrDiv={addrdiv}'
            lines.append(f'    {cat:34s} {kind:11s} x{n}{extra}')
        return '\n'.join(lines)

def diff(a, b):
    ga, gb = a.group_counts(), b.group_counts()
    lines, bad = [], 0
    for key in sorted(set(ga) | set(gb), key=lambda k: (k[0], k[1])):
        if ga.get(key, 0) != gb.get(key, 0):
            bad += 1
            cat, kind, div, k, addrdiv = key
            extra = f' div=0x{div:04x} key={KEYS.get(k)} addrDiv={addrdiv}' if div is not None else ''
            lines.append(f'  DIFF {cat:34s} {kind:11s}{extra}: '
                         f'{ga.get(key,0)} -> {gb.get(key,0)}')
    return lines, bad

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('files', nargs='+')
    ap.add_argument('--arch', default='arm64e')
    ap.add_argument('--json')
    ap.add_argument('--diff', action='store_true',
                    help='diff first two files category-by-category')
    args = ap.parse_args()
    censuses = [Census(f, args.arch) for f in args.files]
    for c in censuses:
        print(c.summary())
    if args.json:
        out = [dict(path=c.path, slices=c.slice_info,
                    slots=[{k: v for k, v in s.items()} for s in c.slots])
               for c in censuses]
        Path(args.json).write_text(json.dumps(out, indent=1, default=str))
        print(f'wrote {args.json}')
    if args.diff:
        if len(censuses) != 2:
            print('--diff needs exactly two files', file=sys.stderr)
            return 2
        lines, bad = diff(censuses[0], censuses[1])
        print(f'\nencoding diff {args.files[0]} -> {args.files[1]}:')
        print('\n'.join(lines) if lines else '  (none)')
        return 1 if bad else 0
    return 0

if __name__ == '__main__':
    sys.exit(main())
