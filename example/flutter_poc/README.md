# Flutter widgets on dartc: proof of concept

Runs Flutter's widgets framework in a shared library that `dartc` compiles. A C
program stands in for Flutter's engine: it adds a view, runs frames when the app
asks, and draws rectangles with CoreGraphics and text with CoreText into PNG
files. It has no GPU, window or input. It is an experiment, not support for
Flutter.

## Run

Tested on macOS ARM64 only, and the host is for macOS only. It needs Xcode's
command line tools, `patch`, network access for packages from pub.dev, and a
checkout of Flutter 3.50.4:

```sh
git clone --depth 1 --branch 3.50.4 https://github.com/flutter/flutter.git ../flutter-3.50.4
```

From the root of this repository, build the compiler of the checkout as
[CONTRIBUTING.md](../../CONTRIBUTING.md) says, then the first demo:

```sh
dart pub get
dart tool/build.dart --checkout="$PWD"
dart example/flutter_poc/tool/run.dart text --flutter=../flutter-3.50.4
```

Later runs need no `--flutter`. Everything that is made goes to
`build/flutter_poc`, the PNG files too. `FRAMES` sets how many frames `heavy`,
`text` and `text_list` time.

| Demo | What it shows |
| --- | --- |
| `counter` | `runApp`, layout, painting, `setState` |
| `features` | A tap, an animation, a list of 10,000 items and a timer |
| `heavy` | Time per frame with 1,000 widgets rebuilding |
| `text` | Styled and wrapped text, other scripts, emoji, a changing label |
| `text_list` | A list of 10,000 rows of text, scrolling |

## What it takes to run

- **In `dartc`:** `@Native` on instance members, `dart:nativewrappers`, and
  `runDueEvents`, without which every call into the app waits for its timers:
  600 ms for one scroll step.
- **`dart:ui`** is compiled as a package. [host_hooks.dart](ui/host_hooks.dart)
  is added, because a host of a `dartc` library cannot call the private
  functions that Flutter's engine calls by name.
- **The framework** is patched by [flutter.patch](flutter.patch) after its
  imports of `dart:ui` are pointed at the package. It adds `hide` clauses for
  names that then clash, removes a few `const` and adds two `!` where the
  released `dartc` 0.9.3 rejected the code, not all of which may be needed with
  this checkout, and runs `compute` on the same thread, because a library has no
  isolates.

## Measured

On a MacBook (ARM64), with no GPU or pixels:

| Screen | Time per frame | Peak memory |
| --- | --- | --- |
| Counter, a few widgets | 3 µs | 5 MB |
| Scrolling the list by 8 px | 6 µs | 8 MB |
| 1,000 widgets rebuilt and laid out | 230 µs | 24 MB |
| A screen of text, one label changing | 26 µs | 9 MB |
| Scrolling the list of text by 8 px | 18 µs | 14 MB |

In the last, Dart code takes about 30% of the time, and Apple's text, graphics
and memory functions most of the rest. With 1,000 widgets, comparing
`runtimeType` takes about a fifth of the time and the collector about a seventh.

## Not covered

Text input, selection, carets and fonts of the app, images, gestures other than
a tap, network, files, plugins and isolates. The host ignores canvas transforms,
clips drawn without a layer and every message to the platform.

Before an app could run on Flutter's engine, `dartc` would also need the C API
of the Dart VM, finalizers for native objects, entry points that the engine
calls by name, isolates in a library, and the support of `flutter_tools`.
