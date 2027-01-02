"""Step 2's engine.py, with an archive that also leaves out the files this folder
writes anew.

    engine.py archive | cc <source> <object> | link <output> <inputs...>
"""
import pathlib, subprocess, sys

here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / 'engine-dartc'))
sys.dont_write_bytecode = True
import engine as step2

# What runtime/ and tonic do for the VM: written anew in this folder.
REPLACED = {f'runtime.{n}.o' for n in (
    'dart_isolate', 'dart_service_isolate', 'dart_snapshot',
    'dart_timestamp_provider', 'dart_vm', 'dart_vm_data',
    'dart_vm_initializer', 'dart_vm_lifecycle', 'isolate_configuration',
    'service_protocol')} | {f'tonic.{n}.o' for n in (
        'dart_message_handler', 'dart_microtask_queue', 'file_loader')}
step2.archive = here / 'build/libengine_shell.a'


def make_archive():
    every = (here.parent / 'engine-dartc/build/engine-files.txt').read_text()
    kept = [o for o in every.splitlines()
            if pathlib.Path(o).name not in REPLACED]
    left_out = len(every.splitlines()) - len(kept)
    files = here / 'build/engine-files.txt'
    files.write_text(''.join(f'{o}\n' for o in kept))
    step2.archive.unlink(missing_ok=True)
    subprocess.run(['xcrun', 'libtool', '-static', '-no_warning_for_no_symbols',
                    '-o', str(step2.archive), '-filelist', str(files)],
                   check=True)
    print(f'{len(kept)} objects and libraries, {left_out} left out')


if __name__ == '__main__':
    action, rest = sys.argv[1], sys.argv[2:]
    if action == 'archive':
        make_archive()
    elif action == 'cc':
        step2.compile_source(*rest)
    else:
        sys.exit(step2.link(rest[0], rest[1:]))
