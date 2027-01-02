"""measure.py build | run [rounds]

build: both windows for the two apps, each app's files kept in build/m-<app>.
run: runs them in turn, VM and dartc, and prints the median of each number.
A window floats on the screen while it runs; leave it in sight.
"""
import pathlib
import shutil
import statistics
import subprocess
import sys

here = pathlib.Path(__file__).resolve().parent
build = here / 'build'
engine = here.parent / 'flutter-engine/flutter/engine/src/out/host_release_arm64'
APPS = {'widget': ('', 'scroll'), 'bench': ('bench_app.dart', 'click,click')}


def make():
    for app, (source, _) in APPS.items():
        subprocess.run(['sh', here / 'window.sh', *([source] if source else [])],
                       check=True)
        keep = build / f'm-{app}'
        shutil.rmtree(keep, ignore_errors=True)
        keep.mkdir(parents=True)
        for name in ('window', 'window-vm', 'libapp.dylib'):
            shutil.copy2(build / name, keep)
        of_vm = (build / 'vm-app' if source
                 else here.parent / 'widget-frame/build/vm')
        shutil.copy2(of_vm / 'app.so', keep)
        shutil.copytree(of_vm / 'assets', keep / 'assets')
        print('built', app)


def once(app, who):
    keep = build / f'm-{app}'
    program = keep / ('window' if who == 'dartc' else 'window-vm')
    snapshot = '-' if who == 'dartc' else keep / 'app.so'
    out = subprocess.run(
        [program, snapshot, engine / 'icudtl.dat', keep / 'assets',
         '--measure', APPS[app][1]],
        env={'DYLD_LIBRARY_PATH': str(keep)}, capture_output=True, text=True,
        timeout=300)
    if out.returncode:
        sys.exit(f'{app} {who} exit {out.returncode}\n{out.stderr[-2000:]}')
    got = {}
    for line in out.stdout.splitlines():
        if not line.startswith('RESULT '):
            continue
        fields = dict(f.split('=') for f in line.split()[1:])
        load = fields.pop('load', None)
        for key, value in fields.items():
            got[f'load{load} {key}' if load else key] = float(value)
    return got


def run(rounds):
    for app in APPS:
        results = {'vm': [], 'dartc': []}
        for who in results:
            once(app, who)  # a first run of a new file is slower: not counted
        for n in range(rounds):
            for who in ('vm', 'dartc') if n % 2 == 0 else ('dartc', 'vm'):
                results[who].append(once(app, who))
        print(f'== {app}: median (lowest-highest) of {rounds} runs')
        print(f'{"":24}{"Dart VM":>26}{"dartc":>26}{"dartc/VM":>10}')
        for key in results['vm'][0]:
            cells, middle = [], []
            for who in ('vm', 'dartc'):
                values = [r[key] for r in results[who]]
                middle.append(statistics.median(values))
                cells.append(f'{middle[-1]:.2f} ({min(values):.2f}-'
                             f'{max(values):.2f})')
            ratio = f'{middle[1] / middle[0]:.2f}' if middle[0] else ''
            print(f'{key:24}{cells[0]:>26}{cells[1]:>26}{ratio:>10}')


if sys.argv[1] == 'build':
    make()
else:
    run(int(sys.argv[2]) if len(sys.argv) > 2 else 5)
