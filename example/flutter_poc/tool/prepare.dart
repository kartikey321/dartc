/// Makes packages of Flutter's framework and of its `dart:ui` that dartc
/// compiles.
library;

import 'dart:io';

/// The release of Flutter that the patch applies to.
const flutterVersion = '3.50.4';

/// What the framework takes from pub.dev, at the versions that were tried.
const _hosted = {
  'characters': '1.4.1',
  'collection': '1.19.1',
  'listen': '1.0.1',
  'material_color_utilities': '0.13.0',
  'meta': '1.19.0',
  'vector_math': '2.4.4',
};

/// Writes to [build] the packages that the demos import, from the checkout of
/// Flutter at [flutter], and installs them with [dartc].
Future<void> prepare(Directory flutter, Directory build, String dartc) async {
  final framework = Directory('${flutter.path}/packages/flutter/lib');
  final ui = Directory('${flutter.path}/engine/src/flutter/lib/ui');
  if (!framework.existsSync() || !ui.existsSync()) {
    throw ArgumentError('${flutter.path} is not a checkout of Flutter.');
  }
  final packages = Directory('${build.path}/packages');
  if (packages.existsSync()) packages.deleteSync(recursive: true);
  final library = Directory('${packages.path}/flutter/lib');
  copy(framework, library);
  copy(ui, Directory('${packages.path}/ui/lib'));
  for (final file in library.listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart')) continue;
    final source = file.readAsStringSync();
    if (!source.contains("'dart:ui'")) continue;
    file.writeAsStringSync(
      source.replaceAll("'dart:ui'", "'package:ui/ui.dart'"),
    );
  }
  File('example/flutter_poc/ui/host_hooks.dart')
      .copySync('${packages.path}/ui/lib/host_hooks.dart');
  await run('patch', [
    '--quiet',
    '--strip=1',
    '--directory=${packages.path}',
    '--input=${File('example/flutter_poc/flutter.patch').absolute.path}',
  ]);
  _writeManifests(build);
  await run(dartc, ['install'], workingDirectory: '${build.path}/app');
}

void _writeManifests(Directory build) {
  void write(String directory, String name, Map<String, String> needs) {
    File('${build.path}/$directory/pubspec.yaml')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        [
          'name: $name',
          'environment:',
          '  sdk: ^3.14.0',
          'dependencies:',
          for (final MapEntry(:key, :value) in needs.entries) '  $key: $value',
          '',
        ].join('\n'),
      );
  }

  write('packages/ui', 'ui', const {});
  write('packages/flutter', 'flutter', {..._hosted, 'ui': '{path: ../ui}'});
  write('app', 'flutter_poc', {
    ..._hosted,
    'dartc': '{path: ${Directory('pub/dartc').absolute.path}}',
    'flutter': '{path: ../packages/flutter}',
    'ui': '{path: ../packages/ui}',
  });
}

/// Copies the Dart files under [from] to the same places under [to].
void copy(Directory from, Directory to) {
  for (final file in from.listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart')) continue;
    final target = File('${to.path}${file.path.substring(from.path.length)}');
    target.parent.createSync(recursive: true);
    file.copySync(target.path);
  }
}

/// Runs [program], showing what it writes, and ends this one if it fails.
Future<void> run(
  String program,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
}) async {
  final process = await Process.start(
    program,
    arguments,
    workingDirectory: workingDirectory,
    environment: environment,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await process.exitCode;
  if (code != 0) {
    stderr.writeln('$program failed with exit code $code.');
    exit(code);
  }
}
