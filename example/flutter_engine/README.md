# The Flutter engine without the Dart VM

An experiment: the engine's own shell runs an app that `dartc` built, on macOS
arm64. It is not a supported way to build Flutter apps.

| Folder | What it is |
| --- | --- |
| `engine-frame` | One frame on the engine with the Dart VM, as the reference |
| `engine-dartc` | The glue: the VM's C API on a table of Dart functions, and a first frame |
| `widget-frame` | Widgets drawn and touched, compared with the VM's pictures |
| `engine-shell` | The engine's shell with its `runtime/` replaced, and a window |
| `engine-tests` | The engine's own `dart:ui` tests on both, with no window |

`dart:ui` is the library `pub/dartc_libraries/lib/ui`. Each folder's README says
what was found there. Measurements in them are of one Mac and one day.

## Setup

You need a checkout of Flutter with a release host build of the engine in
`engine/src/out/host_release_arm64`. This was made at Flutter `ae9b586f34a8`,
with an unchanged checkout.

Compile `dartc` of this checkout, from the root of the repository:

```bash
dart tool/build.dart --checkout=. --with=<a dartc> build/dartc
```

Link the Flutter checkout in:

```bash
mkdir -p example/flutter_engine/flutter-engine
```

```bash
ln -s <flutter checkout> example/flutter_engine/flutter-engine/flutter
```

## Run

From this folder, in this order; each needs what the ones before it built:

```bash
sh widget-frame/run.sh
```

```bash
sh engine-shell/build.sh
```

```bash
python3 -I engine-tests/run.py --jobs 5
```

`sh engine-shell/window.sh` opens a window.

## Known limits

- The engine's tests differ from the VM in 3 of 48 files; see
  `engine-tests/README.md`.
- `dart:ui` works only in the first isolate, and there are no callback handles
  for plugins.
- C code in the app cannot open a native port: the Dart API of a library has no
  functions for them, because a library cannot start the isolate of a handler.
- The scripts here are shell, Python and C, so the repository's rule that tools
  are written in Dart fails on this branch.
- `dart:ui` and the files in `engine-shell/runtime` have Flutter's license,
  `LICENSE.flutter`.
