part of 'developer.dart';

/// Where an object was created whose class asks to track that.
final class const CreationLocation._({
  required final String file,
  required final int line,
  required final int column,
  required final String? name,
}) {
  /// Where [object] was created, which only a class with
  /// `@pragma('track-creation-locations')` can ask to have kept. Constructor
  /// calls do not pass their location yet, so there is none. The official
  /// `dart` has none either unless a tool turns tracking on.
  static CreationLocation? of(Object? object) => null;

  Map<String, Object?> toJsonMap() => {
    'file': file,
    'line': line,
    'column': column,
    'name': ?name,
  };

  @override
  String toString() => [?name, file, line, column].join(':');
}
