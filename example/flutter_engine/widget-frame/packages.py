"""Writes a package config with Flutter's framework and what it depends on.

    packages.py <out.json> [<config whose packages to keep>]

The versions are those of the Flutter checkout's pubspec.lock, read from the pub
cache of this machine.
"""
import json, pathlib, re, sys, urllib.parse

out = pathlib.Path(sys.argv[1])
flutter = pathlib.Path(__file__).resolve().parent.parent / 'flutter-engine/flutter'
cache = pathlib.Path.home() / '.pub-cache/hosted/pub.dev'
lock = (flutter / 'pubspec.lock').read_text()

packages = []
if len(sys.argv) > 2:
    base = pathlib.Path(sys.argv[2]).resolve()
    for package in json.loads(base.read_text())['packages']:
        package['rootUri'] = urllib.parse.urljoin(base.as_uri(), package['rootUri'])
        packages.append(package)


def add(name, root):
    sdk = re.search(r"^  sdk:\s*['\"]?(?:\^|>=\s*)(\d+\.\d+)",
                    (root / 'pubspec.yaml').read_text(), re.M)
    packages[:] = [p for p in packages if p['name'] != name]
    packages.append({'name': name, 'rootUri': root.as_uri(), 'packageUri': 'lib/',
                     'languageVersion': sdk.group(1)})


add('flutter', flutter / 'packages/flutter')
for name in ('characters', 'collection', 'listen', 'material_color_utilities',
             'meta', 'vector_math'):
    version = re.search(rf'^  {name}:\n(?:    .*\n)*?    version: "([^"]+)"',
                        lock, re.M).group(1)
    add(name, cache / f'{name}-{version}')

out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps({'configVersion': 2, 'packages': packages}, indent=1))
