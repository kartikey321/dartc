// The Dart functions that stand behind the VM's C interface (vm.cc), which
// `connect` hands to it.
import 'dart:convert';
import 'dart:ffi';
import 'dart:nativewrappers';
import 'dart:typed_data';
import 'dart:ui' as ui;

@Native<Void Function(Int32, Pointer<Void>)>(symbol: 'vm_give')
external void _give(int at, Pointer<Void> function);
@Native<Void Function(Pointer<Void>)>(symbol: 'vm_start')
external void _start(Pointer<Void> apiData);
@Native<Void Function(Pointer<Uint8>, IntPtr)>(
  symbol: 'vm_took_bytes',
  isLeaf: true,
)
external void _tookBytes(Pointer<Uint8> data, int length);
@Native<Void Function(Pointer<Void>, Int32, IntPtr)>(
  symbol: 'vm_took_data',
  isLeaf: true,
)
external void _tookData(Pointer<Void> data, int type, int length);
// --- What vm.cc calls, in the order of its table ----------------------------

Object? _lookupClass(Object name) => name;
Object? _construct(Object type) => ui.engineConstruct(type as String);
void _setNativeField(Object object, int value) =>
    setNativeAddress(object as NativeFieldWrapperClass1, value);
int _getNativeField(Object object) => object is NativeFieldWrapperClass1
    ? nativeAddressOf(object)
    : -1;

Object? _invoke(Object closure, Object list) {
  final a = list as List<Object?>;
  if (closure is ui.EngineHook) {
    closure.run(a);
    return null;
  }
  return switch (a.length) {
    0 => (closure as Function)(),
    1 => (closure as Function)(a[0]),
    2 => (closure as Function)(a[0], a[1]),
    // A decoded frame comes with its duration and what went wrong.
    3 => (closure as Function)(a[0], a[1], a[2]),
    // GlyphInfo and LineMetrics, which dart:ui hands to C to fill in.
    7 => (closure as Function)(a[0], a[1], a[2], a[3], a[4], a[5], a[6]),
    9 => (closure as Function)(
      a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8],
    ),
    _ => throw UnsupportedError('${a.length} arguments'),
  };
}

int _isList(Object object) => object is List ? 1 : 0;
int _length(Object list) => (list as List).length;
Object? _get(Object list, int at) => (list as List)[at];
Object? _set(Object list, int at, Object? value) {
  (list as List)[at] = value;
  return null;
}

Object? _newInt(int value) => value;
double _toDouble(Object value) => (value as num).toDouble();
Object? _filled(Object fill, int length) => switch (fill) {
  int() => List<int>.filled(length, fill),
  double() => List<double>.filled(length, fill),
  String() => List<String>.filled(length, fill),
  _ => List<Object?>.filled(length, fill),
};
Object? _newString(Pointer<Uint8> data, int length) =>
    utf8.decode(data.asTypedList(length));
Object? _utf8(Object string) {
  final bytes = utf8.encode(string as String);
  _tookBytes(bytes.address, bytes.length);
  return null;
}

// The order of Dart_TypedData_Type.
Object? _newTypedData(int type, int length) => switch (type) {
  0 => ByteData(length),
  1 => Int8List(length),
  2 => Uint8List(length),
  4 => Int16List(length),
  5 => Uint16List(length),
  6 => Int32List(length),
  7 => Uint32List(length),
  8 => Int64List(length),
  9 => Uint64List(length),
  10 => Float32List(length),
  11 => Float64List(length),
  _ => throw UnsupportedError('typed data of type $type'),
};

/// Lends C the memory of typed data, which never moves in dartc's heap.
Object? _acquire(Object data) {
  switch (data) {
    case ByteData():
      final bytes = Uint8List.view(data.buffer, data.offsetInBytes);
      _tookData(bytes.address.cast(), 0, data.lengthInBytes);
    case Int8List():
      _tookData(data.address.cast(), 1, data.length);
    case Uint8List():
      _tookData(data.address.cast(), 2, data.length);
    case Int16List():
      _tookData(data.address.cast(), 4, data.length);
    case Uint16List():
      _tookData(data.address.cast(), 5, data.length);
    case Int32List():
      _tookData(data.address.cast(), 6, data.length);
    case Uint32List():
      _tookData(data.address.cast(), 7, data.length);
    case Int64List():
      _tookData(data.address.cast(), 8, data.length);
    case Uint64List():
      _tookData(data.address.cast(), 9, data.length);
    case Float32List():
      _tookData(data.address.cast(), 10, data.length);
    case Float64List():
      _tookData(data.address.cast(), 11, data.length);
    default:
      throw ArgumentError.value(data, 'data', 'not typed data');
  }
  return null;
}

Object? _getField(Object name) => ui.engineGetField(name as String);
Object? _setField(Object name, Object? value) {
  ui.engineSetField(name as String, value);
  return null;
}

Object? _newDouble(double value) => value;
Object? _newBool(int value) => value != 0;
int _toInt(Object value) => value as int;
int _stringLength(Object string) => (string as String).length;
void _toUtf16(Object string, Pointer<Uint16> buffer, int length) {
  final text = string as String;
  for (var i = 0; i < length; i++) {
    buffer[i] = text.codeUnitAt(i);
  }
}

int _isClosure(Object object) =>
    object is Function || object is ui.EngineHook ? 1 : 0;
Object? _newList(int length) => List<Object?>.filled(length, null);
Object? _string(Object? object) => '$object';
int _isInt(Object object) => object is int ? 1 : 0;

Object? _throwLater(Object exception) {
  ui.engineThrowLater(exception);
  return null;
}

void connect() {
  ui.engineSetUp();
  final functions = <Pointer>[
    Pointer.fromFunction<Handle Function(Handle)>(_lookupClass),
    Pointer.fromFunction<Handle Function(Handle)>(_construct),
    Pointer.fromFunction<Void Function(Handle, Int64)>(_setNativeField),
    Pointer.fromFunction<Int64 Function(Handle)>(_getNativeField, -1),
    Pointer.fromFunction<Handle Function(Handle, Handle)>(_invoke),
    Pointer.fromFunction<Int8 Function(Handle)>(_isList, 0),
    Pointer.fromFunction<Int64 Function(Handle)>(_length, 0),
    Pointer.fromFunction<Handle Function(Handle, Int64)>(_get),
    Pointer.fromFunction<Handle Function(Handle, Int64, Handle)>(_set),
    Pointer.fromFunction<Handle Function(Int64)>(_newInt),
    Pointer.fromFunction<Double Function(Handle)>(_toDouble, 0.0),
    Pointer.fromFunction<Handle Function(Handle, Int64)>(_filled),
    Pointer.fromFunction<Handle Function(Pointer<Uint8>, Int64)>(_newString),
    Pointer.fromFunction<Handle Function(Handle)>(_utf8),
    Pointer.fromFunction<Handle Function(Int64, Int64)>(_newTypedData),
    Pointer.fromFunction<Handle Function(Handle)>(_acquire),
    Pointer.fromFunction<Handle Function(Handle)>(_getField),
    Pointer.fromFunction<Handle Function(Handle, Handle)>(_setField),
    Pointer.fromFunction<Handle Function(Double)>(_newDouble),
    Pointer.fromFunction<Handle Function(Int64)>(_newBool),
    Pointer.fromFunction<Int64 Function(Handle)>(_toInt, 0),
    Pointer.fromFunction<Int64 Function(Handle)>(_stringLength, 0),
    Pointer.fromFunction<Void Function(Handle, Pointer<Uint16>, Int64)>(
      _toUtf16,
    ),
    Pointer.fromFunction<Int8 Function(Handle)>(_isClosure, 0),
    Pointer.fromFunction<Handle Function(Int64)>(_newList),
    Pointer.fromFunction<Handle Function(Handle)>(_string),
    Pointer.fromFunction<Int8 Function(Handle)>(_isInt, 0),
    Pointer.fromFunction<Handle Function(Handle)>(_throwLater),
  ];
  for (var i = 0; i < functions.length; i++) {
    _give(i, functions[i].cast());
  }
  _start(NativeApi.initializeApiDLData);
}
