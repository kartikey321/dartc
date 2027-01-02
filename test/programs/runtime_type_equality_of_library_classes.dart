// Objects of different classes of the libraries can have one type, so their
// classes alone do not tell their types apart.
// official: Dart 3.14.0 shows private classes, such as `_Uri` of sdk/lib/core/uri.dart.
import 'dart:typed_data';

@pragma('vm:never-inline')
bool sameUri(Uri a, Object b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool sameSet(Set<int> a, Object b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool sameBytes(Uint8List a, Object b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool sameIterable(Iterable<int> a, Object b) => a.runtimeType == b.runtimeType;

String bits(Iterable<bool> all) => all.map((b) => b ? '1' : '0').join();

void main() {
  final uris = [Uri.parse('a:b'), Uri.parse('http://u@h:80/p?q#f'), Uri()];
  final sets = <Set<int>>[
    <int>{1},
    Set<int>.of([1]),
    Set<int>.identity(),
  ];
  final bytes = [Uint8List(1), Uint8List.view(Uint8List(1).buffer)];
  final iterables = <Iterable<int>>[
    [1].map((x) => x),
    [1].where((x) => true),
    Iterable<int>.generate(1),
  ];
  final all = <Object>[...uris, ...sets, ...bytes, ...iterables, 1];
  for (final a in uris) {
    print(bits([for (final b in all) sameUri(a, b)]));
  }
  for (final a in sets) {
    print(bits([for (final b in all) sameSet(a, b)]));
  }
  for (final a in bytes) {
    print(bits([for (final b in all) sameBytes(a, b)]));
  }
  for (final a in iterables) {
    print(bits([for (final b in all) sameIterable(a, b)]));
  }
}
