// What an app needs from the host that dartc cannot do itself.
import 'dart:convert';
import 'dart:ffi';
import 'dart:nativewrappers';
import 'dart:typed_data';

typedef SetAddress = Void Function(Handle, IntPtr);
typedef ReadColor = Void Function(Handle, Pointer<Float>);
typedef Nothing = Handle Function();
typedef GetAddress = IntPtr Function(Handle);
typedef ReadString = IntPtr Function(Handle, Pointer<Uint8>, IntPtr);
typedef ReadInts = Void Function(Handle, Pointer<Int32>, IntPtr);

@Native<
  Void Function(
    Pointer<NativeFunction<SetAddress>>,
    Pointer<NativeFunction<ReadColor>>,
    Pointer<NativeFunction<Nothing>>,
    Pointer<NativeFunction<GetAddress>>,
    Pointer<NativeFunction<ReadString>>,
    Pointer<NativeFunction<ReadInts>>,
    Pointer<NativeFunction<Nothing>>,
  )
>(symbol: 'host_init')
external void hostInit(
  Pointer<NativeFunction<SetAddress>> setAddress,
  Pointer<NativeFunction<ReadColor>> readColor,
  Pointer<NativeFunction<Nothing>> nothing,
  Pointer<NativeFunction<GetAddress>> getAddress,
  Pointer<NativeFunction<ReadString>> readString,
  Pointer<NativeFunction<ReadInts>> readInts,
  Pointer<NativeFunction<Nothing>> noBoxes,
);

void setAddress(Object object, int address) =>
    setNativeAddress(object as NativeFieldWrapperClass1, address);

int getAddress(Object object) =>
    nativeAddressOf(object as NativeFieldWrapperClass1);

/// `null`, for the host to give where Flutter's engine reports no error.
Object? nothing() => null;

void readColor(Object data, Pointer<Float> rgba) {
  final paint = data as ByteData;
  for (var i = 0; i < 3; i++) {
    rgba[i] = paint.getFloat32(4 + 4 * i, Endian.little);
  }
  rgba[3] = 1 - paint.getFloat32(16, Endian.little);
}

/// Gives the host what it cannot do for itself.
void connect() => hostInit(
  Pointer.fromFunction<SetAddress>(setAddress),
  Pointer.fromFunction<ReadColor>(readColor),
  Pointer.fromFunction<Nothing>(nothing),
  Pointer.fromFunction<GetAddress>(getAddress, 0),
  Pointer.fromFunction<ReadString>(readString, 0),
  Pointer.fromFunction<ReadInts>(readInts),
  Pointer.fromFunction<Nothing>(noBoxes),
);

/// Writes [text] as UTF-8 to [out], whole code points up to [room] bytes, and
/// gives how many bytes that is.
int readString(Object text, Pointer<Uint8> out, int room) {
  final bytes = utf8.encode(text as String);
  var length = bytes.length;
  if (length > room) {
    length = room;
    while (length > 0 && bytes[length] & 0xC0 == 0x80) {
      length--;
    }
  }
  for (var i = 0; i < length; i++) {
    out[i] = bytes[i];
  }
  return length;
}

void readInts(Object list, Pointer<Int32> out, int room) {
  final values = list as Int32List;
  for (var i = 0; i < values.length && i < room; i++) {
    out[i] = values[i];
  }
}

/// The boxes of the placeholders of a paragraph that has none.
Object? noBoxes() => Float32List(0);
