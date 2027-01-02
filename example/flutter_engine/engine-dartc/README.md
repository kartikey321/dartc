# Step 2 of the porting plan: does `lib/ui` run on dartc?

2027-01-02, macOS ARM64, engine `ae9b586f34a`, our compiler `765cd68b` plus
step 1's experimental patch for medz/dartc#1020. **Yes, for one frame.**

`sh build.sh` compiles `../engine-frame/frame.dart` with dartc, links it with the
engine's own `lib/ui`, tonic, Skia and text code with the Dart VM left out, draws
the frame and saves `build/frame.png`. It is byte for byte the frame that the VM
drew (`../engine-frame/run.sh`): 30 runs of 30. The program has no VM code in it.

| File | What it is |
| --- | --- |
| `engine.py` | Archives the engine build's objects without the VM; compiles and links with the engine's flags |
| `connect.dart` | The Dart functions behind the VM's C functions, shared with `../engine-shell` |
| `glue.dart` | The app library of this step: the app, and what `host.cc` enters it by |
| `vm.cc` | The VM's C interface on top of dartc |
| `natives.py` | A symbol for each of `dart:ui`'s 232 natives |
| `host.cc` | Does the shell's job and paints each frame as the engine's rasterizer does |
| `compiler/` | A separate copy of the compiler, with `lib/ui/engine_hooks.dart` |

## A widget screen

`../widget-frame` draws a Flutter widget screen this way, also identical to the
VM's, also after taps and scrolls. It added a host loop and found two compiler
bugs; see its README.
`engine_hooks.dart` is a copy of `pub/dartc_libraries/lib/ui/engine_hooks.dart`.
`idle_collect_test.dart` closes the room for new objects at random moments and
checks all that it holds: `dartc build` it, then run it with rounds and size.

## What it does not do yet

- **Threads.** All of it happens inside calls into Dart, on one thread. An app
  with a window needs the engine's UI thread to do the same; see
  `../threads-experiment`.
- **No shell.** `host.cc` stands in for it: no window, no real input and no real
  vsync. It answers platform messages with nothing.
- **Little of `lib/ui` is exercised.** 29 VM functions stop the program when
  reached, and 4 of the engine's 19 hooks are wired.
- The glue calls a Dart closure with 0, 1, 2, 7 or 9 arguments, which is what
  the engine's C++ asks for today. External typed data is copied.
- An error that C++ throws or propagates stops the program.
- Skia's CPU renderer, not Impeller.
