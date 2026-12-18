#!/usr/bin/env python3
import collections, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from audit_fixups import Census

ISA_CATEGORIES = ('class.isa', 'metaclass.isa',
                  'cfstring.isa', 'constant_object.isa')
SUPER_CATEGORIES = ('class.superclass', 'metaclass.superclass')

def census(path):
    print(f'{path}:')
    for arch in ('arm64', 'arm64e'):
        c = Census(path, arch)
        if not c.slice_info:
            continue
        isa = collections.Counter(s['kind'] for s in c.slots
                                  if s['category'] in ISA_CATEGORIES)
        sup = collections.Counter(s['kind'] for s in c.slots
                                  if s['category'] in SUPER_CATEGORIES)
        const = collections.Counter(s['kind'] for s in c.slots
                                    if s['category'] in
                                    ('cfstring.isa', 'constant_object.isa'))
        print(f'  {arch} slice: isa: {dict(isa)} superclass: {dict(sup)}')
        print(f'    constant-object slots: {dict(const)} '
              f'(cfstring + global block + constant collections)')

if __name__ == '__main__':
    for p in sys.argv[1:]:
        census(p)
