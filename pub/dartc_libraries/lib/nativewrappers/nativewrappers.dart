/// What the host of a program gives it as objects of C.
library;

import 'package:dartc_libraries/event_loop.dart';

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

/// The address by which C knows [object], which C gets where it takes the
/// object as a pointer. A host reads it for an object that it gets as a handle.
/// `null` is the null pointer.
int nativeAddressOf(NativeFieldWrapperClass1? object) =>
    object?._nativeAddress ?? 0;

/// [nativeAddressOf] for the object that a method of C is called on. C takes
/// that to be there, so one whose address was cleared, as by `dispose`, is an
/// error here, as with the official `dart`.
int nativeReceiverAddressOf(NativeFieldWrapperClass1 object) {
  final address = object._nativeAddress;
  if (address != 0) return address;
  throw StateError(
    'A Dart object attempted to access a native peer, but the native peer has '
    'been collected (nullptr). This is usually the result of calling methods '
    'on a native-backed object when the native resources have already been '
    'disposed.',
  );
}

/// For a library whose host has a loop of its own, such as a user interface.
///
/// A library that calls this does not wait for its timers before an export or a
/// callback returns: it runs only what is due. The host calls on an export that
/// calls this again when the time that it gives has passed, in nanoseconds, or
/// -1 if no timer is set.
int runDueEvents() => runWhatIsDue();
