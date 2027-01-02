"""    report.py stubs    writes build/stubs.s from the errors in build/link.log
    report.py report   writes missing.txt and prints the counts
"""
import collections, pathlib, re, subprocess, sys

archive = '../engine-dartc/build/libengine_novm.a'
# Files of the engine that a port writes anew, their headers kept.
RUNTIME = {f'runtime.{n}.o' for n in (
    'dart_isolate', 'dart_isolate_group_data', 'dart_service_isolate',
    'dart_snapshot', 'dart_timestamp_provider', 'dart_vm', 'dart_vm_data',
    'dart_vm_initializer', 'dart_vm_lifecycle', 'isolate_configuration',
    'service_protocol')}
REWRITTEN = RUNTIME | {'tonic.dart_message_handler.o', 'tonic.file_loader.o'}


def run(*command, text=None):
    return subprocess.run(command, input=text, capture_output=True, text=True,
                          check=True).stdout


def missing_symbols():
    """Each undefined symbol of the first link, and the objects that use it."""
    missing, symbol = collections.defaultdict(set), None
    for line in pathlib.Path('build/link.log').read_text().splitlines():
        if m := re.match(r'ld64\.lld: error: undefined symbol: (.*)', line):
            symbol = m[1]
            missing[symbol]
        elif symbol and line.startswith('>>>'):
            if m := re.search(r'/([^/]+?\.(?:a\([^)]*\)|o|dylib)):\(', line):
                missing[symbol].add(m[1].split('(')[-1].rstrip(')'))
    return missing


def stubs():
    missing = missing_symbols()
    raw = [s for s in run('nm', '-u', archive).split() if 'dart3bin' in s]
    names = dict(zip(run('c++filt', text='\n'.join(raw)).splitlines(), raw))
    out = [f'_{s}' if s.startswith('Dart_') else names[s] for s in missing]
    pathlib.Path('build/stubs.s').write_text(
        ''.join(f'.globl {n}\n{n}:\n  brk #1\n' for n in out))


def live_objects():
    """The engine's objects that the stubbed link kept."""
    text = pathlib.Path('build/map.txt').read_text()
    return set(re.findall(r'^\[\s*\d+\] .*libengine_novm\.a\(([^)]*)\)',
                          text, re.M))


def symbols(kept):
    """What each kept object defines and what it needs."""
    defined, undefined = (collections.defaultdict(set) for _ in range(2))
    current = None
    for line in run('nm', '-C', archive).splitlines():
        if m := re.match(r'(?:.*libengine_novm\.a\()?([^ ()]+\.o)\)?:$', line):
            current = m[1]
        elif current in kept and (m := re.match(
                r'\s*[0-9a-f]* ([A-Za-z]) (.*)', line)):
            if m[1] == 'U':
                undefined[current].add(m[2])
            elif m[1] in 'TSDB':
                defined[current].add(m[2])
    return defined, undefined


def report():
    missing = missing_symbols()
    step2 = set(re.findall(r'^LACKS\((Dart_\w+)\)', pathlib.Path(
        '../engine-dartc/build/lacks.cc').read_text(), re.M))
    gone = {s for s, users in missing.items() if users <= REWRITTEN}
    stays = set(missing) - gone

    lines = ['# Missing when the engine is linked without the Dart VM.',
             '# "step 2" marks what lib/ui alone already lacked.']
    for title, group in (('Used by code that stays', stays),
                         ('Used only by files to be written anew', gone)):
        lines.append(f'\n## {title}: {len(group)}')
        for s in sorted(group):
            mark = 'step 2' if s in step2 else ''
            users = ' '.join(sorted(o.removesuffix('.o') for o in missing[s]))
            lines.append(f'{s.split("(")[0]:52} {mark:7} {users}')
    pathlib.Path('missing.txt').write_text('\n'.join(lines) + '\n')

    print(f'{len(missing)} missing symbols: '
          f'{sum(s.startswith("Dart_") for s in missing)} of the VM\'s C API, '
          f'{sum(not s.startswith("Dart_") for s in missing)} of its dart:io')
    print(f'  {len(gone)} only used by files to be written anew')
    print(f'  {len(stays)} used by code that stays: {len(stays & step2)} known '
          f'from step 2, {len(stays - step2)} new: '
          + ' '.join(sorted(s.split('(')[0] for s in stays - step2)))

    defined, undefined = symbols(live_objects())
    wanted = collections.Counter()
    for name, o in {n: o for o in RUNTIME for n in defined[o]}.items():
        if any(name in u for k, u in undefined.items() if k not in RUNTIME):
            wanted[o.removeprefix('runtime.').removesuffix('.o')] += 1
    print(f'{sum(wanted.values())} C++ functions of runtime/ that the new files '
          'must provide: '
          + ', '.join(f'{o} {n}' for o, n in wanted.most_common()))


{'stubs': stubs, 'report': report}[sys.argv[1]]()
