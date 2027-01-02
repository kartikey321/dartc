"""Runs the engine's own dart:ui tests, without a window, in the engine with the
Dart VM and in the engine without it with the app built by dartc.

    run.py [--jobs N] [test name...]      all of testing/dart by default

Needs what ../engine-shell/build.sh has built. Results go to build/results.json
and the output of each run to build/<test>/{vm,dartc}.log.
"""
import concurrent.futures, json, os, pathlib, re, subprocess, sys, time
import urllib.parse

here = pathlib.Path(__file__).resolve().parent
shell = here.parent / 'engine-shell'
step2 = here.parent / 'engine-dartc'
flutter = here.parent / 'flutter-engine/flutter/engine/src/flutter'
out = here.parent / 'flutter-engine/flutter/engine/src/out/host_release_arm64'
sdk = flutter / 'prebuilts/macos-arm64/dart-sdk'
include = flutter / 'third_party/dart/runtime/include'
checkout = here.parents[2]
dartc = checkout / 'build/dartc'
build = here / 'build'


def run(command, **options):
    return subprocess.run([str(c) for c in command], check=True,
                          capture_output=True, text=True, **options)


def packages(config):
    """The packages of [config], with absolute roots."""
    found = json.loads(config.read_text())['packages']
    for package in found:
        package['rootUri'] = urllib.parse.urljoin(
            config.resolve().as_uri(), package['rootUri'])
    return found


def prepare():
    build.mkdir(exist_ok=True)
    engine = packages(flutter / '.dart_tool/package_config.json')
    names = {p['name'] for p in engine}
    extra = [p for p in packages(checkout / '.dart_tool/package_config.json')
             if p['name'] not in names]
    (build / 'packages.json').write_text(
        json.dumps({'configVersion': 2, 'packages': engine + extra}))
    flags = ['-O1', '-I', out]
    run(['clang', *flags, '-DDARTC', '-Dmain=host_main', '-c', '-o',
         build / 'host.o', here / 'test_host.c'])
    run(['clang', *flags, here / 'test_host.c', '-L', out, '-lflutter_engine',
         f'-Wl,-rpath,{out}', '-framework', 'CoreFoundation',
         '-o', build / 'host-vm'])


def link(library):
    """The host without the VM is linked once; each test brings its library."""
    if (build / 'host').exists():
        return
    objects = (shell / 'build/objects').read_text().split()
    objects = [library if o == 'build/libapp.dylib' else shell / o
               for o in objects]
    run([sys.executable, '-I', shell / 'engine.py', 'link', build / 'host',
         build / 'host.o', *objects, shell / 'build/lacks.o',
         '-framework', 'CoreFoundation', '-framework', 'CoreGraphics',
         '-framework', 'ImageIO', '-Wl,-export_dynamic'])


def gold(folder):
    """Where the tests of pictures put theirs."""
    return f'-DkSkiaGoldWorkDirectoryKey={folder}/gold'


def compile_dartc(test, folder):
    source = (shell / 'shell.dart').read_text()
    connect = os.path.relpath(step2 / 'connect.dart', folder)
    source = source.replace('../engine-dartc/connect.dart', connect)
    source = source.replace('build/app_under_test.dart', 'app_under_test.dart')
    (folder / 'shell.dart').write_text(source)
    (folder / 'app_under_test.dart').write_text(f"export '{test.as_uri()}';\n")
    (folder / '.dart_tool').mkdir(exist_ok=True)
    (folder / '.dart_tool/package_config.json').write_text(
        (build / 'packages.json').read_text())
    run([dartc, 'build', folder / 'shell.dart', '--emit', 'shared', gold(folder),
         '-o', folder / 'libapp.dylib'], cwd=folder)


def compile_vm(test, folder):
    run([sdk / 'bin/dartaotruntime',
         sdk / 'bin/snapshots/frontend_server_aot.dart.snapshot',
         '--sdk-root', f'{out}/flutter_patched_sdk/', '--target=flutter',
         '--aot', '--tfa', '-Ddart.vm.product=true', gold(folder),
         '--packages', build / 'packages.json',
         '--output-dill', folder / 'app.dill', test])
    run([out / 'gen_snapshot', '--deterministic',
         '--snapshot_kind=app-aot-elf', f'--elf={folder}/app.so',
         folder / 'app.dill'])


END = re.compile(r'All tests passed!|Some tests failed\.|All tests skipped|'
                 r'No tests ran\.')


def execute(host, app, folder, name, seconds=60):
    """Runs until package:test says that it is done."""
    (folder / 'assets').mkdir(exist_ok=True)
    env = dict(os.environ, DYLD_LIBRARY_PATH=str(folder),
               FLUTTER_BUILD_DIRECTORY=str(out))
    lines, ended = [], False
    process = subprocess.Popen(
        [str(host), str(app), str(out / 'icudtl.dat'), str(folder / 'assets'),
         str(seconds)],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env,
        cwd=flutter / 'testing/dart')
    for raw in process.stdout:
        line = raw.decode(errors='replace').rstrip('\n')
        lines.append(line)
        if END.search(line):
            ended = True
            process.kill()
            break
    process.wait()
    (folder / f'{name}.log').write_text('\n'.join(lines) + '\n')
    counts = [m for l in lines if (m := re.match(
        r'(?:\d\d:\d\d )?\+(\d+)(?: ~(\d+))?(?: -(\d+))?:', l))]
    last = counts[-1] if counts else None
    failed = sorted({re.sub(r'^(?:\d\d:\d\d )?\+[^:]*: ', '', l)[:-4]
                     for l in lines if l.endswith(' [E]')})
    if ended:
        end = 'done'
    elif process.returncode == 3:
        end = 'hung'
    else:
        stop = [l for l in lines if re.search(
            r'glue lacks|lacks|[Ee]rror|abort|Check failed', l)]
        end = f'crashed ({process.returncode}) ' + (stop[0][:200] if stop else '')
    return {'end': end, 'passed': int(last[1]) if last else 0,
            'skipped': int(last[2] or 0) if last else 0,
            'failed': int(last[3] or 0) if last else 0, 'failures': failed,
            'last': next((l for l in reversed(lines) if l.strip()), '')[:200]}


def one(test):
    folder = build / test.stem
    folder.mkdir(exist_ok=True)
    result = {}
    for engine, compile in (('vm', compile_vm), ('dartc', compile_dartc)):
        start = time.time()
        try:
            compile(test, folder)
        except subprocess.CalledProcessError as error:
            text = error.stdout + error.stderr
            (folder / f'{engine}.log').write_text(text)
            result[engine] = {'end': 'does not compile',
                              'last': text.strip()[:600]}
            continue
        if engine == 'vm':
            result[engine] = execute(build / 'host-vm', folder / 'app.so',
                                     folder, engine)
        else:
            link(folder / 'libapp.dylib')
            result[engine] = execute(build / 'host', '-', folder, engine)
        result[engine]['seconds'] = round(time.time() - start)
    return result


def brief(r):
    if r['end'] != 'done':
        return f"{r['end'][:90]}"
    return f"+{r['passed']} ~{r['skipped']} -{r['failed']} ({r['seconds']}s)"


def main():
    arguments = sys.argv[1:]
    jobs = 4
    if arguments[:1] == ['--jobs']:
        jobs, arguments = int(arguments[1]), arguments[2:]
    tests = sorted((flutter / 'testing/dart').glob('*_test.dart'))
    if arguments:
        tests = [t for t in tests if t.stem in arguments or
                 t.stem.removesuffix('_test') in arguments]
    prepare()
    (build / 'host').unlink(missing_ok=True)
    results = {}
    # The first alone, as the others use what it links.
    batches = [tests[:1], tests[1:]]
    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        for batch in batches:
            futures = {pool.submit(one, t): t for t in batch}
            for future in concurrent.futures.as_completed(futures):
                test = futures[future]
                results[test.stem] = r = future.result()
                print(f"{test.stem:44} vm {brief(r['vm']):28} "
                      f"dartc {brief(r['dartc'])}", flush=True)
                (build / 'results.json').write_text(
                    json.dumps(results, indent=1, sort_keys=True))


main()
