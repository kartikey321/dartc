"""Writes the generated files.

    natives.py <build folder>

natives.s has a symbol for each of dart:ui's natives, which jumps through
native_table; dartc looks these up by name when they are first called. names.cc
has their names.
"""
import pathlib, re, sys

build = pathlib.Path(sys.argv[1])
engine = pathlib.Path(__file__).resolve().parent.parent / 'flutter-engine/flutter/engine/src/flutter'

table = (engine / 'lib/ui/dart_ui.cc').read_text()
table = table.split('#define FFI_FUNCTION_LIST', 1)[1].split('#define FFI_FUNCTION_INSERT', 1)[0]
known = {'::'.join(m.replace(' ', '').split(',')) for m in re.findall(r'\bV\(([^)]*)\)', table)}

names = sorted(known)

lines = ['.text']
for i, name in enumerate(names):
    lines += [f'.globl "_{name}"', '.p2align 2', f'"_{name}":',
              '  adrp x16, _native_table@PAGE',
              '  add x16, x16, _native_table@PAGEOFF',
              f'  ldr x16, [x16, #{8 * i}]', '  br x16']
(build / 'natives.s').write_text('\n'.join(lines) + '\n')
(build / 'names.cc').write_text(
    '#include "natives.h"\n'
    f'extern "C" const int native_count = {len(names)};\n'
    f'extern "C" void* native_table[{len(names)}] = {{}};\n'
    f'extern "C" const char* const native_names[{len(names)}] = {{\n'
    + ''.join(f'    "{name}",\n' for name in names) + '};\n')

print(f'{len(names)} natives exported')
