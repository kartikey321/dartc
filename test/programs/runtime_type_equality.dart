// Comparisons of runtimeType, which may answer from the class alone.
class Shape {
  const Shape();
}

class Circle extends Shape {}

class Square extends Shape {}

class Box<T> extends Shape {}

class IntBox extends Box<int> {}

class Pretends extends Shape {
  @override
  Type get runtimeType => Circle;
}

class Flips extends Shape {
  int n = 0;
  @override
  Type get runtimeType => (n++).isEven ? int : String;
}

mixin Marked {}

class MarkedCircle extends Circle with Marked {}

class _Hidden extends Shape {}

enum Side { left, right }

class Key {
  Key(this.value);
  final int value;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is Key && other.value == value;
  }

  @override
  int get hashCode => value;
}

class SubKey extends Key {
  SubKey(super.value);
}

class Holder<T> {
  Holder(this.value);
  final T value;

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType &&
      other is Holder<T> &&
      other.value == value;

  @override
  int get hashCode => value.hashCode;
}

@pragma('vm:never-inline')
bool same(Shape a, Shape b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool differ(Shape a, Shape b) => a.runtimeType != b.runtimeType;

@pragma('vm:never-inline')
bool sameNullable(Shape? a, Shape? b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool sameOrNone(Shape a, Shape? b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool sameAny(Shape a, Object? b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool anySame(Object? a, Shape b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool bothAny(Object? a, Object? b) => a.runtimeType == b.runtimeType;

Box<T> boxOf<T>() => Box<T>();

extension on Shape {
  bool like(Shape other) => runtimeType == other.runtimeType;
}

String bits(Iterable<bool> all) => all.map((b) => b ? '1' : '0').join();

void main() {
  final shapes = <Shape>[
    const Shape(),
    Circle(),
    Square(),
    Box<int>(),
    Box<String>(),
    boxOf<int>(),
    boxOf<double>(),
    IntBox(),
    Pretends(),
    MarkedCircle(),
    _Hidden(),
    Box<Box<int>>(),
    boxOf<Box<int>>(),
  ];
  for (final a in shapes) {
    print(bits([for (final b in shapes) same(a, b)]));
    print(bits([for (final b in shapes) differ(a, b)]));
    print(bits([for (final b in shapes) a.like(b)]));
  }
  final others = <Object?>[
    ...shapes,
    null,
    1,
    2.5,
    true,
    'text',
    (1, 2),
    <int>[],
    Side.left,
    main,
    Circle,
  ];
  for (final a in shapes) {
    print(bits([for (final b in others) sameAny(a, b)]));
    print(bits([for (final b in others) anySame(b, a)]));
  }
  for (final a in others) {
    print(bits([for (final b in others) bothAny(a, b)]));
  }
  final nullable = <Shape?>[null, Circle(), Square(), Pretends()];
  for (final a in nullable) {
    print(bits([for (final b in nullable) sameNullable(a, b)]));
  }
  final keys = <Object>[Key(1), Key(1), Key(2), SubKey(1), SubKey(1), 1];
  for (final a in keys) {
    print(bits([for (final b in keys) a == b]));
  }
  final holders = <Object>[
    Holder<int>(1),
    Holder<int>(1),
    Holder<num>(1),
    Holder<String>('1'),
    1,
  ];
  for (final a in holders) {
    print(bits([for (final b in holders) a == b]));
  }
  swapped();
  lateSecond();
  // A nullable object on the other side, where one class has its own getter.
  for (final a in shapes) {
    print(bits([for (final b in nullable) sameOrNone(a, b)]));
  }
  // Closed and open instances of one generic class.
  final closed = Box<int>();
  final boxes = <Object>[
    boxOf<int>(),
    boxOf<String>(),
    Box<int>(),
    Box<String>(),
  ];
  print(bits([for (final b in boxes) closed.runtimeType == b.runtimeType]));
  print(bits([for (final b in boxes) b.runtimeType != closed.runtimeType]));
  final records = <Record>[(1, 2), ('a', 'b'), (3, 4), (a: 1)];
  for (final a in records) {
    print(bits([for (final b in records) a.runtimeType == b.runtimeType]));
  }
  // A class whose getter answers anew each time, on both sides.
  final flips = Flips();
  print(flips.runtimeType == flips.runtimeType);
  print(same(flips, flips));
  print(same(flips, flips));
  print(flips.n);
  // Reading a late local runs its value first, in the order of the source.
  late final first = _made('first');
  late final second = _made('second');
  print(first.runtimeType == second.runtimeType);
  final circle = Circle();
  print([
    circle.runtimeType == Circle().runtimeType,
    circle.runtimeType == Circle,
    Circle().runtimeType == circle.runtimeType,
    shapes[1].runtimeType == shapes[9].runtimeType,
  ]);
}

// A getter that changes the variable that is read after it.
class Swap {
  Swap(this.then);
  final void Function() then;
  @override
  Type get runtimeType {
    then();
    return int;
  }
}

void swapped() {
  Object b = 'text';
  final a = Swap(() => b = 1);
  print(a.runtimeType == b.runtimeType);
  Object c = 'text';
  final Object d = Swap(() => c = 2);
  print(d.runtimeType == c.runtimeType);
  Object e = 3;
  final f = Swap(() => e = 'text');
  print(e.runtimeType == f.runtimeType);
  print(f.runtimeType == e.runtimeType);
}

// A late variable that is read second runs its value after the first getter.
void lateSecond() {
  late final second = _made('second value');
  final Object first = Swap(() => print('first getter'));
  print(first.runtimeType == second.runtimeType);
}

Shape _made(String name) {
  print(name);
  return Square();
}
