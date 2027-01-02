@Tags(['native'])
library;

import 'dart:io';

import 'package:test/test.dart';

import 'support/c.dart';
import 'support/compile.dart';

void main() {
  test('instance members call C with their object', () async {
    final work = Directory.systemTemp.createTempSync('dartc-members-');
    addTearDown(() => work.deleteSync(recursive: true));
    final library = '${work.path}/members.${LibraryKind.shared.extension}';
    await compileSharedC('test/native_members/members.c', library);
    final program = '${work.path}/members.exe';
    final built = await command([
      'build',
      'test/native_members/members.dart',
      ...['--asset', 'test:members=$library', '--no-hooks'],
      ...['-o', program],
    ]);
    expect(built.code, 0, reason: built.errors);
    await expectRuns(
      program,
      output: 'true true\nspecial\n5000050007 7\n20000\n5 true\ngone\n',
    );
  });
}
