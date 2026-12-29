/// What the host of a program gives it as objects of C.
library;

/// An object that C knows by an address, which the object keeps.
///
/// A `@Native` function takes such an object as a `Pointer<Void>`, and C then
/// gets that address.
class NativeFieldWrapperClass1() {
  int _nativeAddress = 0;
}

/// Gives [object] the address by which C knows it.
void setNativeAddress(NativeFieldWrapperClass1 object, int address) =>
    object._nativeAddress = address;

/// What C gets where it takes [object] as a pointer.
// The compiler calls it.
// ignore: unused_element
int _nativeAddressOf(NativeFieldWrapperClass1 object) => object._nativeAddress;
