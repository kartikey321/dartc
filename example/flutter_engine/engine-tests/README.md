# The engine's own dart:ui tests

2027-01-02. `run.py` runs `testing/dart` of the engine in the engine with the
Dart VM and in the engine without it, with the app built by dartc, under
`test_host.c`. It opens no window. All 48 files take about 3 minutes with
`--jobs 5`. It needs `../engine-shell/build.sh` to have run.

    python3 -I run.py --jobs 5          # all
    python3 -I run.py paragraph color   # some

Each run's output is in `build/<test>/{vm,dartc}.log`, the counts in
`build/results.json`.

## Result

42 files give the same counts and the same failing tests on both. In the files
that finish on both, the VM passes 226 tests and dartc 224. The other 105 fail
on the VM too: this host has not all that `flutter_tester` is given (assets are
not built, for one).

These 6 differ:

| File | Why |
| --- | --- |
| `decode_image_from_pixels_sync` | An exception that C++ throws stops the program. The VM does not finish it either. |
| `isolate_name_server`, `spawn` | Send ports are not in the glue (`Dart_SendPortGetIdEx`). |
| `isolate` | A library cannot start an isolate (dartc#1006). |
| `plugin_utilities` | Callback handles are not in the glue (`Dart_ClosureFunction`). |
| `http_allow_http_connections` | The zone value `#flutter.io.allow_http` that bans plain HTTP is not heeded by dartc's `dart:io`. |

Of the 42, five are no check: `canvas`, `gpu` and `high_bitrate_texture` wait on
both for the tool that compares pictures, `compositing` stops on both, and
`decode_image_from_pixels_sync` is above.

## What it found, all fixed the same day

- An error that nothing caught, in async code, ended the whole app. dartc does
  that for a program; an app goes on. `dart:ui` now sets `onUncaughtError` to
  report to `PlatformDispatcher.onError`, and else print.
- A method of a native object called after `dispose` gave C++ a null pointer and
  the app segfaulted. The VM throws a `StateError`. This was a bug of our
  `@Native` instance members in dartc (`nativeReceiverAddressOf`).
- The glue handed back null in place of what a closure returned to C++, so line
  metrics and glyph info were always null.
- `Dart_IsInteger` was missing.
