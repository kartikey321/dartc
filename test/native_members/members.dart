/// Instance members with `@Native`: C gets their object first, as a handle or,
/// for a `NativeFieldWrapperClass1`, as the address that the object keeps.
@DefaultAsset('test:members')
library;

import 'dart:ffi';
import 'dart:nativewrappers';

typedef SetAddress = Void Function(Handle, IntPtr);

@Native<Void Function(Pointer<NativeFunction<SetAddress>>)>(symbol: 'host_init')
external void hostInit(Pointer<NativeFunction<SetAddress>> setAddress);

void setAddress(Object object, int address) =>
    setNativeAddress(object as NativeFieldWrapperClass1, address);

class Named {
  Named(this.name);
  final String name;

  @Native<Handle Function(Handle)>(symbol: 'echo')
  external Object me();
}

class Special extends Named {
  Special() : super('special');
}

class Counter extends NativeFieldWrapperClass1 {
  Counter() {
    _create();
  }

  @Native<Void Function(Handle)>(symbol: 'Counter_create')
  external void _create();

  @Native<Void Function(Pointer<Void>, Int64)>(symbol: 'Counter_add')
  external void add(int n);

  @Native<Int64 Function(Pointer<Void>)>(symbol: 'Counter_total', isLeaf: true)
  external int total();

  @Native<Void Function(Pointer<Void>, Pointer<Void>)>(symbol: 'Counter_merge')
  external void merge(Counter other);

  @Native<
    Int64 Function(Pointer<Void>, Pointer<NativeFunction<Void Function()>>)
  >(symbol: 'Counter_totalAfter')
  external int totalAfter(Pointer<NativeFunction<Void Function()>> during);
}

late WeakReference<Counter> watched;
var held = false;

/// Keeps the compiler from leaving allocations out.
List<int>? sink;

/// Allocates until the collector has run, and looks whether the object of the
/// running call is still there.
void collect() {
  for (var i = 0; i < 2000; i++) {
    sink = List.filled(1000, i);
  }
  held = watched.target != null;
}

/// Nothing but the call itself uses the object from here on.
int totalOfOneUse() {
  final counter = Counter()..add(5);
  watched = WeakReference(counter);
  return counter.totalAfter(Pointer.fromFunction<Void Function()>(collect));
}

void main() {
  hostInit(Pointer.fromFunction<SetAddress>(setAddress));
  final plain = Named('plain');
  final Named special = Special();
  print('${identical(plain.me(), plain)} ${identical(special.me(), special)}');
  final me = special.me;
  print((me() as Named).name);
  final a = Counter(), b = Counter();
  for (var i = 1; i <= 100000; i++) {
    a.add(i);
    // Allocations, so that the collector runs between calls of C.
    if (i % 100 == 0) sink = List.filled(1000, i);
  }
  b.add(7);
  a.merge(b);
  print('${a.total()} ${b.total()}');
  var made = 0;
  for (var i = 0; i < 20000; i++) {
    made += (Counter()..add(1)).total();
  }
  print(made);
  final total = totalOfOneUse();
  print('$total $held');
  // An object whose address was cleared, as by `dispose`.
  final gone = Counter();
  setNativeAddress(gone, 0);
  try {
    gone.add(1);
  } on StateError {
    print('gone');
  }
}
