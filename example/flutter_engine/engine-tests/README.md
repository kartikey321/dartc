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

45 files give the same counts and the same failing tests on both. Tests that
fail on both do so for want of something this host does not give, such as built
assets.

These 3 differ:

| File | Why |
| --- | --- |
| `isolate_name_server` | Another isolate uses `dart:ui`, which the glue does not serve: its functions belong to the isolate that gave them. It stops and says so. Without that test the other passes. |
| `isolate` | The same limit: a `dart:ui` function called in another isolate. |
| `plugin_utilities` | Callback handles need the name, class and library of a function at run time, which `dartc` does not keep. |

Six of the 45 are no check: `canvas`, `gpu` and `high_bitrate_texture` wait on
both for the tool that compares pictures, `compositing` stops on both,
`decode_image_from_pixels_sync` does not finish on either, and every test of
`gpu_shader_reload` is skipped.

## What it found, all fixed

- An error that nothing caught, in async code, ended the whole app. `dart:ui`
  now sets `onUncaughtError` to report to `PlatformDispatcher.onError`, and else
  print.
- A method of a native object called after `dispose` gave C++ a null pointer and
  the app segfaulted. The VM throws a `StateError`. This was a bug of our
  `@Native` instance members in dartc.
- The glue handed back null in place of what a closure returned to C++, so line
  metrics and glyph info were always null.
- `Dart_IsInteger` was missing.
- An error that C++ throws stopped the app. `Dart_ThrowException` returns now,
  the engine's code returns right after it, and `dart:ui` throws.
- Send ports were not in the glue.
- `dart:io` did not ask the engine's rule for plain HTTP, so the zone value
  `#flutter.io.allow_http` was ignored.
