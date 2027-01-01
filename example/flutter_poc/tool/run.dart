/// Builds one demo and runs it, from the root of the repository:
///
///     run.dart <demo> [--flutter=<checkout>] [--dartc=<path>] [--symbols]
///
/// `--flutter` is needed the first time, to prepare Flutter's sources.
library;

import 'dart:io';

import 'prepare.dart';
import 'stubs.dart';

const _source = 'example/flutter_poc';
const _build = 'build/flutter_poc';

/// The C program that drives each demo, and how many frames it times.
const _demos = {
  'counter': ('host.c', null),
  'features': ('features_host.c', null),
  'heavy': ('host.c', 3000),
  'text': ('host.c', 10000),
  'text_list': ('host.c', 10000),
};

Future<void> main(List<String> arguments) async {
  String? option(String name) => [
    for (final argument in arguments)
      if (argument.startsWith('--$name=')) argument.substring(name.length + 3),
  ].lastOrNull;
  final names = [
    for (final argument in arguments)
      if (!argument.startsWith('--')) argument,
  ];
  final demo = names.length == 1 ? _demos[names.single] : null;
  if (demo == null || !Directory(_source).existsSync()) {
    stderr.writeln(
      'Run from the root of the repository, with one of these demos: '
      '${_demos.keys.join(', ')}.',
    );
    exitCode = 64;
    return;
  }
  final name = names.single;
  final (host, frames) = demo;
  final dartc = File(option('dartc') ?? 'build/dartc').absolute.path;
  final flutter = option('flutter');
  if (flutter != null) {
    await prepare(Directory(flutter), Directory(_build), dartc);
  }
  if (!File('$_build/app/.dart_tool/package_config.json').existsSync()) {
    stderr.writeln('Pass --flutter=<a checkout of Flutter $flutterVersion>.');
    exitCode = 64;
    return;
  }
  copy(Directory('$_source/app'), Directory('$_build/app/lib'));
  final library = 'lib$name.dylib';
  await run(dartc, [
    'build',
    'app/lib/$name.dart',
    '--emit',
    'shared',
    if (arguments.contains('--symbols')) '--symbols',
    '-o',
    library,
  ], workingDirectory: _build);
  File('$_build/stubs.c').writeAsStringSync(
    stubs(Directory('$_build/packages/ui/lib'), Directory('$_source/host')),
  );
  await run('xcrun', [
    'clang',
    '-O2',
    '-o',
    name,
    '../../$_source/host/$host',
    'stubs.c',
    library,
    '-Wl,-export_dynamic',
    for (final framework in [
      'CoreGraphics',
      'CoreText',
      'ImageIO',
      'CoreFoundation',
    ]) ...['-framework', framework],
    '-lobjc',
  ], workingDirectory: _build);
  await run(
    './$name',
    const [],
    workingDirectory: _build,
    environment: {
      'DYLD_LIBRARY_PATH': '.',
      if (frames != null) 'FRAMES': Platform.environment['FRAMES'] ?? '$frames',
    },
  );
}
