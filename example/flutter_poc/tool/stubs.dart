/// Writes a C stub for every native function of `dart:ui` that the host lacks.
///
/// A stub of a function without a result says that it was called, once, and
/// does nothing. Any other stops the program, so that no made-up value gets to
/// Dart.
library;

import 'dart:io';

final _native = RegExp(
  r"@Native<(.*?)>\s*\([^()]*?symbol:\s*'([^']+)'",
  dotAll: true,
);
final _given = RegExp(r'NAMED\("([^"]+)"\)');

/// The C source of the stubs for the natives that the Dart files in [ui]
/// declare and no C file in [host] names.
String stubs(Directory ui, Directory host) {
  Iterable<String> sources(Directory directory, String suffix) => directory
      .listSync()
      .whereType<File>()
      .where((file) => file.path.endsWith(suffix))
      .map((file) => file.readAsStringSync());
  final given = {
    for (final source in sources(host, '.c'))
      for (final match in _given.allMatches(source)) match[1]!,
  };
  final results = {
    for (final source in sources(ui, '.dart'))
      for (final match in _native.allMatches(source))
        match[2]!: match[1]!.split('Function').first.trim(),
  };
  final out = StringBuffer('#include <stdio.h>\n#include <stdlib.h>\n');
  var number = 0;
  for (final symbol in results.keys.toList()..sort()) {
    if (given.contains(symbol)) continue;
    final name = 'stub${number++}';
    final body = results[symbol] == 'Void'
        ? 'static int said; if (!said++) '
              'fprintf(stderr, "host ignores $symbol\\n");'
        : 'fprintf(stderr, "host lacks $symbol, which gives '
              '${results[symbol]}\\n"); exit(1);';
    out
      ..writeln('void $name(void) __asm__("_$symbol");')
      ..writeln('void $name(void) { $body }');
  }
  stderr.writeln(
    'natives of dart:ui: ${results.length}, given by the host: '
    '${given.where(results.containsKey).length}',
  );
  return out.toString();
}
