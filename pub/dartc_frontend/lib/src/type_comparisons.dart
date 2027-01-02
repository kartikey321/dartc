part of '../dartc_frontend.dart';

/// Comparisons of the runtimeType of two objects.
extension on _Builder {
  /// Whether [own] and [other], which both read runtimeType, give equal types,
  /// or null where they do not or their classes are not known. One function
  /// answers it, and where it is written all classes are known.
  ValueId? _sameTypes(Node own, Node other) {
    final first = _typeRead(own), second = _typeRead(other);
    if (first == null || second == null) return null;
    final values = [first(), second()];
    if (!values.any(_isOneObject) ||
        values.any((v) => v.kind != _Value.managed && v.kind is! _Instances)) {
      return null;
    }
    // The spaces keep this apart from the members of the program.
    return _defer(
      Declaration(
        library: 'dartc:members',
        name: '${values.first.kind.key}.same type as ${values.last.kind.key}',
      ),
      values,
      _Value.boolean,
      (f, words) => f._compareTypes(words.first, words.last),
    ).word;
  }

  bool _isOneObject(_Typed value) => switch (value.kind) {
    _Instances(nullable: false) => true,
    _ => false,
  };

  /// What gives the object whose runtimeType [node] reads, if reading the object
  /// has no effect and the getter is that of Object as far as the source tells.
  _Typed Function()? _typeRead(Node node) {
    final read = source.bare(node);
    if (source.kind(read) != .name && source.kind(read) != .property) {
      return null;
    }
    final get = source.meant(read);
    if (get is! GetterElement || get.name != 'runtimeType') return null;
    final owner = get.enclosingElement;
    if (owner is! ClassElement || !owner.isDartCoreObject) return null;
    final (target, _) = _selection(read);
    if (target != null && source.kind(target) != .thisExpression) {
      final local = source.meant(target);
      if (local is! VariableElement || !_locals.containsKey(local)) return null;
      // Reading a late local can run its value. A closure can change a boxed
      // one while a getter runs, so it is read only when its turn comes.
      if (local.isLate || closures.boxed.contains(local)) return null;
    }
    return () => _receiver(target);
  }

  /// [_sameTypes] of [first] and [second], one of which is one object. Two
  /// objects of one class have the same type if the class alone tells it. Where
  /// no two classes can show one type, that answers for all objects.
  _Typed _compareTypes(_Typed first, _Typed second) {
    var (object, other) = (first, second);
    if (!_isOneObject(object)) (object, other) = (second, first);
    final classes = sources._ask(() => objects.all(object.kind as _Instances));
    final message = _message(.getter, 'runtimeType');
    // A class with a getter of its own can answer as it likes.
    final told = [
      for (final c in classes)
        if (_ownMember(c, message) == null && !_shownOf(c).isOpen) c,
    ];
    _Typed types() => _boolean(
      _equality(
        _send(first, message, const [], model.typeType),
        _send(second, message, const [], model.typeType),
      ),
    );
    if (told.isEmpty) return types();
    final tag = _define(ClassTag(object.word));
    final theirs = _isOneObject(other)
        ? ClassTag(other.word)
        : ValueTag(_toGeneral(other).word, _tags);
    final equal = _define(WordEquals(tag, _define(theirs)));
    var known = _boolean(equal);
    if (told.length < classes.length) {
      known = _choose(
        equal,
        () => _matchTags(
          {for (final c in classes) c.tag},
          () => tag,
          {for (final c in told) c.tag},
        ),
        () => _flag(false),
      );
    } else if (_showTypesOfTheirOwn(classes, other)) {
      return known;
    }
    return _choose(known.word, () => _flag(true), types);
  }

  /// Whether no object of another class can have the type of one of [classes],
  /// where [other] is what they are compared with. A record gives a record type,
  /// which no class shows.
  bool _showTypesOfTheirOwn(List<_Class> classes, _Typed other) {
    final message = _message(.getter, 'runtimeType');
    final shown = <InterfaceElement, int>{};
    // Objects that are known by their classes need not be among the others.
    for (final c in {
      ..._covered(),
      ...classes,
      if (other.kind case final _Instances kind)
        ...sources._ask(() => objects.all(kind)),
    }) {
      if (!c.type.isDartCoreRecord && _ownMember(c, message) != null) {
        return false;
      }
      shown.update(_shownElement(c), (n) => n + 1, ifAbsent: () => 1);
    }
    // None counts for a class that shows another type than its own.
    return classes.every((c) => shown[c.element] == 1);
  }

  InterfaceElement _shownElement(_Class c) =>
      (_publicType(c.type) ?? c.type).element;
}
