// Comparisons of runtimeType where no class has a getter of its own, so that
// the classes of the objects can answer them.
class Node {
  Node(this.id);
  final int id;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is Node && other.id == id;
  }

  @override
  int get hashCode => id;
}

class Leaf extends Node {
  Leaf(super.id);
}

class Other extends Node {
  Other(super.id);
}

mixin Marked on Node {}

class MarkedLeaf extends Leaf with Marked {
  MarkedLeaf(super.id);
}

class AliasLeaf = Leaf with Marked;

class _Hidden extends Node {
  _Hidden(super.id);
}

// Objects of one class with different type arguments.
class Box<T> {
  @override
  bool operator ==(Object other) => other.runtimeType == runtimeType;

  @override
  int get hashCode => 0;
}

class IntBox extends Box<int> {}

class Boxed<T> extends Node {
  Boxed(super.id);
}

// Compared only as what they are declared to be, never as an unknown value.
class Apart {}

class Wing extends Apart {}

class Tail extends Apart {}

enum Side { left, right }

// No generic class is among these, so their classes answer for all objects.
class Point {
  @override
  bool operator ==(Object other) => other.runtimeType == runtimeType;

  @override
  int get hashCode => 0;
}

class Deep extends Point {}

class Deeper extends Deep {}

class Wide extends Point {}

@pragma('vm:never-inline')
bool pointAs(Point a, Object? b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool asPoint(Object? a, Point b) => a.runtimeType != b.runtimeType;

@pragma('vm:never-inline')
bool points(Point? a, Point b) => a?.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool apart(Apart a, Apart b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool apartDiffer(Apart a, Apart? b) => a.runtimeType != b.runtimeType;

@pragma('vm:never-inline')
bool sameAs(Node a, Object? b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool asSame(Object? a, Node b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool sameNodes(Node a, Node b) => a.runtimeType == b.runtimeType;

@pragma('vm:never-inline')
bool sameShortly(Node a, Node? b) => b?.runtimeType == a.runtimeType;

@pragma('vm:never-inline')
bool sameObjects(Object a, Object? b) => a.runtimeType == b.runtimeType;

Box<T> boxOf<T>() => Box<T>();

Boxed<T> boxedOf<T>(int id) => Boxed<T>(id);

String bits(Iterable<bool> all) => all.map((b) => b ? '1' : '0').join();

void main() {
  final nodes = <Node>[
    Node(1),
    Leaf(1),
    Other(1),
    MarkedLeaf(1),
    AliasLeaf(1),
    _Hidden(1),
    Boxed<int>(1),
    Boxed<String>(1),
    boxedOf<int>(1),
    boxedOf<double>(1),
  ];
  final dots = <Point>[Point(), Deep(), Deeper(), Wide()];
  final others = <Object?>[
    ...nodes,
    ...dots,
    Box<int>(),
    Box<String>(),
    boxOf<int>(),
    boxOf<Node>(),
    IntBox(),
    null,
    1,
    1 << 62,
    2.5,
    true,
    'text',
    'π',
    (1, 2),
    (a: Leaf(1)),
    <int>[],
    <int, int>{},
    <int>{},
    Side.left,
    main,
    () => 1,
    Leaf,
    Object(),
    Exception('x'),
    StateError('x'),
    Duration.zero,
    StringBuffer(),
    Wing(),
  ];
  for (final a in nodes) {
    print(bits([for (final b in others) sameAs(a, b)]));
    print(bits([for (final b in others) asSame(b, a)]));
    print(bits([for (final b in nodes) sameNodes(a, b)]));
    print(bits([for (final b in nodes) sameShortly(a, b)]));
    print(bits([for (final b in others) a == b]));
  }
  for (final a in dots) {
    print(bits([for (final b in others) pointAs(a, b)]));
    print(bits([for (final b in others) asPoint(b, a)]));
    print(
      bits([
        for (final b in [null, ...dots]) points(b, a),
      ]),
    );
    print(bits([for (final b in others) a == b]));
  }
  for (final a in others) {
    if (a != null) print(bits([for (final b in others) sameObjects(a, b)]));
    if (a is Box) print(bits([for (final b in others) a == b]));
  }
  final parts = <Apart>[Apart(), Wing(), Tail()];
  for (final a in parts) {
    print(bits([for (final b in parts) apart(a, b)]));
    print(
      bits([
        for (final b in [...parts, null]) apartDiffer(a, b),
      ]),
    );
  }
  // One generic class whose objects have tags of their own for their arguments.
  final closed = Box<int>();
  final boxes = <Object>[
    boxOf<int>(),
    boxOf<String>(),
    Box<int>(),
    Box<String>(),
  ];
  print(bits([for (final b in boxes) closed.runtimeType == b.runtimeType]));
  print(bits([for (final b in boxes) b.runtimeType != closed.runtimeType]));
  print(sameShortly(Leaf(1), null));
  print(Side.left.runtimeType == Side.right.runtimeType);
}
