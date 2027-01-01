### ✨ New

- **`@Native` works on instance members.** C gets the object first, as a `Handle`, or as a `Pointer<Void>` for an object of a `NativeFieldWrapperClass1`.
- **`dart:nativewrappers` has `NativeFieldWrapperClass1`**, whose objects keep the address by which C knows them. A host gives it with `setNativeAddress`.
