"""Reuses the engine build's objects and flags, leaving the Dart VM out.

    engine.py archive              makes build/libengine_novm.a
    engine.py cc <source> <object>  compiles with the engine's own flags
    engine.py link <output> <inputs...>  links against the archive
"""
import pathlib, shlex, subprocess, sys

here = pathlib.Path(__file__).resolve().parent
source = here.parent / 'flutter-engine/flutter/engine/src'
out = source / 'out/host_release_arm64'
archive = here / 'build/libengine_novm.a'


def ninja(*args):
    return subprocess.run(['/opt/homebrew/bin/ninja', '-C', str(out), '-t', *args],
                          capture_output=True, text=True, check=True).stdout


def make_archive():
    listing = ninja('query', 'libflutter_engine.dylib')
    listing = listing.split('input:', 1)[1].split('outputs:', 1)[0]
    objects = [line.split()[-1] for line in listing.splitlines()[1:] if line.strip()]
    # The VM is the part dartc replaces.
    kept = [o for o in objects
            if o.endswith(('.o', '.a')) and 'third_party/dart/runtime' not in o]
    archive.parent.mkdir(exist_ok=True)
    archive.unlink(missing_ok=True)
    files = here / 'build/engine-files.txt'
    files.write_text(''.join(f'{out / o}\n' for o in kept))
    subprocess.run(['xcrun', 'libtool', '-static', '-no_warning_for_no_symbols',
                    '-o', str(archive), '-filelist', str(files)], check=True)
    print(f'{len(kept)} objects and libraries, {archive.stat().st_size >> 20} MB')


def compile_source(source_file, object_file):
    command = ninja('commands', 'obj/flutter/lib/ui/ui.ui_dart_state.o')
    words = shlex.split(command.strip().splitlines()[-1])
    flags = []
    skip = False
    for word in words[:words.index('-c')]:
        if skip:
            skip = False
        elif word in ('-MF',):
            skip = True
        elif word not in ('-MMD', '-Werror', '-g2'):
            flags.append(word)
    subprocess.run([*flags, '-c', str(pathlib.Path(source_file).resolve()),
                    '-o', str(pathlib.Path(object_file).resolve())],
                   cwd=out, check=True)


def link(output, inputs):
    command = ninja('commands', 'libflutter_engine.dylib')
    line = next(l for l in command.splitlines() if ' -shared ' in l)
    words = shlex.split(line[line.index('../../flutter/buildtools'):])
    clang, flags = words[0], []
    i = 1
    while i < len(words):
        word = words[i]
        if word in ('-o', '-isysroot', '-arch', '-framework'):
            if word != '-o':
                flags += [word, words[i + 1]]
            i += 2
            continue
        if word in (';', '&&', 'then', 'fi', '||') or word.endswith(';'):
            break
        if not (word == '-shared' or 'install_name' in word or 'filelist' in word
                or 'object_path_lto' in word):
            flags.append(word)
        i += 1
    paths = [str(pathlib.Path(p).resolve()) if pathlib.Path(p).exists() else p
             for p in inputs]
    result = subprocess.run(
        [clang, *flags, '-o', str(pathlib.Path(output).resolve()), *paths,
         str(archive)], cwd=out, capture_output=True, text=True)
    sys.stdout.write(result.stdout + result.stderr)
    return result.returncode


if __name__ == '__main__':
    action, rest = sys.argv[1], sys.argv[2:]
    if action == 'archive':
        make_archive()
    elif action == 'cc':
        compile_source(*rest)
    else:
        sys.exit(link(rest[0], rest[1:]))
