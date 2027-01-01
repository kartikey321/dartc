### ✨ New

- **`CreationLocation.of` of `dart:developer` can be called.** It gives null, as no constructor call passes its location yet. A program that calls it was refused, so Flutter's `WidgetsFlutterBinding.ensureInitialized()` did not build with assertions, as `dartc test` builds it.
