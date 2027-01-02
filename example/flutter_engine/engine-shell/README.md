# The engine's own shell, without the Dart VM

2027-01-02, macOS ARM64, engine `ae9b586f34a`.

A Flutter app built by dartc runs in the engine's own shell. A real embedder
host calls `FlutterEngineRun`, and the shell, the runtime controller, the
rasterizer and `lib/ui` are the engine's, with no stand-in. The Dart VM is not
in the program.

`sh build.sh` builds `host.c` against the engine with the VM and against the
engine without it, runs both on `../widget-frame/app.dart` with the same touches,
and compares the pictures. **All 6 are identical.** `sh build.sh timers_app.dart`
does the same for an app that fills in from a microtask, timers and a periodic
timer; its pictures are identical too.

## A window

`sh window.sh` builds `window.m`, a host with a real window, for both engines.
Run the dartc one with:

    build/window $(cat build/window.args)

and the VM's with `build/window-vm $(cat build/window-vm.args)`. The engine draws
with Impeller over Metal, as a Flutter app on macOS does unless it says
otherwise (`--skia` for Skia). Click the button; scroll the list with the
trackpad or a wheel. Dragging it with the mouse does not scroll, which is
Flutter's rule on a desktop. The window can be resized.

`--shots <folder>` sends the host's own events through the window (a click, wheel
ticks, a trackpad gesture, a resize), saves each presented frame as read back
from Metal, and quits. **The dartc pictures are identical to the VM's**, all 5,
in 3 runs of each, and with `--skia` once. At rest either window takes about no
CPU. A screen capture of the window was refused by macOS, so that the frames
show on screen rests on your own eyes. No person's click has been tried either.

Mouse events are turned into pointer events as the macOS embedder turns them.
The app's messages to the engine are answered with nothing, so the cursor stays
an arrow. The host sends the lifecycle state; whether the app took it was not
checked. There is no keyboard input.

## Speed, memory and size

`python3 -I measure.py build`, then `python3 -I measure.py run 5`. It runs both
windows in turn on the widget screen, scrolled a step each frame, and on
`bench_app.dart`, which rebuilds 1,000 boxes and then changes 200 texts each
frame. One Mac (M3 Pro), on battery, other apps running, 120 Hz. Medians of 5
runs, after one run that is not counted:

| | Dart VM | dartc |
| --- | --- | --- |
| UI thread per frame, scroll: p50 / p99 ms | 0.46 / 1.67 | 0.40 / 1.60 |
| UI thread per frame, boxes: p50 / p99 ms | 1.40 / 3.42 | 1.26 / 3.37 |
| UI thread per frame, texts: p50 / p99 ms | 3.86 / 4.60 | 3.72 / 4.71 |
| Longest frame, texts: median of runs, worst run, ms | 5.2, 6.3 | 6.6, 10.2 |
| Late frames of 600 | 1-2 | 0-2 |
| Memory at rest, widget / bench app, MiB | 63 / 42 | 57 / 37 |
| Memory at most, widget / bench app, MiB | 238 / 221 | 226 / 226 |
| Start to first frame, widget / bench app, ms | 260 / 285 | 316 / 241 |
| Engine, app and host, stripped, MiB | 17.3 | 13.0 |

- **Speed:** no difference that the runs can tell apart. The ranges of the two
  overlap on every load.
- **Memory:** 6 to 7 MiB less at rest, and within 6% either way at most.
- **Start:** no steady difference.
- **Size:** a quarter less, but not like for like. The VM's engine has TLS and
  the rest of `dart:io` for any app; this app uses no network, and the dartc
  build has neither. Both keep the embedder's whole interface (41 of its 43
  names are in the dartc host). `bash size.sh` measures it, after `window.sh`.

Where the UI thread's time goes with dartc, from one 4 s sample of each load:

| | boxes | texts |
| --- | --- | --- |
| Dart code | 68% | 18% |
| Engine C++ and the host's event loop | 30% | 81% |
| The glue (`vm.cc`) | 2% | 1% |

On the boxes, marking for garbage collection is the largest single function
(6.5%), and `runtimeType` with its `==` is about 5%, which widgets compare on
every rebuild. The texts are mostly shaping, which is the same engine code in
both. The VM turns `a.runtimeType == b.runtimeType` into a check of the two
classes (`aot_call_specializer.cc`). dartc made both type objects first; see
below for what its copy does now.

### Comparing runtime types

In dartc's copy, `a.runtimeType == b.runtimeType` can now be answered from the
classes of the objects (`type_comparisons.dart`). It applies where both sides
read `runtimeType` from `this` or a local, as `Widget.canUpdate` and most `==`
methods do.

- **Where the classes settle it,** only the classes are compared and no type is
  built: every class the object can be of shows its own type, no other class
  shows it, and no class has a `runtimeType` of its own (records aside).
- **Where only some do,** as with generic widgets among them, equal classes
  still answer and the rest runs as before. This costs a few bytes a place, and
  without it the widget update check keeps the whole cost (7 to 10% of samples).
- **Size:** in the app, code and constant data are 23,940 bytes smaller than
  without the change (the file 33 KB, by page rounding). The first version, which
  only added the check, made its code 5.0 KB larger. dartc itself grows by 6.4 KB
  on Linux x64, which its size gate would fail. Of 180 programs 4 grew, by up to
  360 bytes of code, all written for this.
- **The work is gone from the app:** no samples in the `runtimeType` code in 3
  runs, against 11 to 15% before. **No frame time shows it.**
- **Memory:** no change seen.
- **Checked:** four test programs, three of which print what the VM prints. Each
  condition of the shortcut has a test that fails without it. A local that a
  closure changes is left out: an earlier version read it too early, and gave a
  wrong answer. The 5 widget screens are identical to the VM's.

### Slow frames and garbage collection

dartc's copy collects in the engine's idle time, but only when new objects would
likely run out of room before the next notice (`engineIdleCollect`, in
`../engine-dartc/engine_hooks.dart`). `IDLE_GC=0` turns it off. `HOST_SPIN=2.6`
is the control for both engines: the host keeps the thread busy that long after
each frame, once the engine's idle notice has run. `gc-timing.patch` times each
collection.

Only **the task that builds the frame** is timed (the `TASK` lines), so neither
engine's idle work counts. Medians of 3 interleaved runs of 2,400 frames, on a
busy Mac, with the Dart VM beside:

| p50 / p99 ms | dartc before | dartc, idle collection | Dart VM |
| --- | --- | --- | --- |
| Boxes, as is | 1.38 / 3.39 | 1.18 / 2.48 | 1.97 / 3.18 |
| Boxes, kept busy | 0.66 / 1.74 | 0.65 / 1.32 | 0.78 / 1.25 |
| Texts, as is | 3.91 / 4.79 | 3.87 / 4.43 | 3.97 / 4.54 |
| Texts, kept busy | 3.03 / 4.22 | 2.97 / 3.92 | 3.05 / 3.73 |

- **Garbage collection made dartc's slow boxes frames.** Kept busy, their p99
  went from 1.74 to 1.32 ms, level with the VM's 1.25 ms (the runs overlap). As
  is, dartc's 2.44 to 2.48 ms is below the VM's 3.03 to 3.21 ms.
- **The typical boxes frame is shorter than the VM's,** and the text load is
  level.
- **dartc's idle work takes longer** than the VM's: p99 of the other tasks
  between two frames is 0.9 to 1.8 ms against 0.6 to 1.4 ms.
- **Peak memory** was 226 MB, against the VM's 217 to 222 MB.
- **It costs more collections,** about 530 in 2,400 boxes frames instead of 403.
- **The same work takes about twice as long** when the thread rests between
  frames, most likely as the processor slows down. Compare runs only with runs
  that are as busy.
- **It does not make the slow text frames.** In an earlier test the longest of
  each run took 5.4 to 10.6 ms, most with no collection in them, and their
  processor time was about their whole time.
- **It cannot help a frame that leaves no idle time.** A collection then happens
  where it did before.
- **Checked:** the 5 widget screens are identical to the VM's with it on and off;
  a program that closes the room at random moments kept all it held, also built
  to test the collector (`--stress=2`, up to 1.9 million collections); none of
  dartc's 166 test programs differs. The load screens cannot be compared byte for
  byte, as each run saves a slightly different frame, also between 2 runs of the
  VM.

How others do this: the Dart VM collects young objects at the same notice if the
space is nearly full and the pause is expected to fit. Unity and Unreal split a
collection into slices over frames, and Go marks while the program runs. Those
need the program to track its writes during a collection, which is a larger
change to dartc.

A fault of mine cost the first scroll runs every other frame (9.2 s for 600
frames, 500 late): `vm.cc` said that a thread was always in the isolate, so the
shell posted pointer events where it should have dispatched them at once. It now
answers between `Dart_EnterIsolate` and `Dart_ExitIsolate` only. dartc itself
answers as the Dart 3.14 VM does (checked inside a call, after an exit, and on a
thread of C).

## What was written

| File | What it replaces or adds |
| --- | --- |
| `runtime/vm.cc` | The VM's life, its data and snapshot, what to launch, the development tools (which serve nothing) |
| `runtime/isolate.cc` | `DartIsolate`: makes the state behind the app library and starts `main` |
| `runtime/tonic.cc` | The microtask queue and message handler of tonic; posts a task for the next timer |
| `vm_calls.cc` | Two more VM calls |
| `shell.dart` | The app library: the whole host runs inside one export of it |
| `host.c` | `../widget-frame/vm_host.c`, with the platform and UI thread as the main thread |
| `window.m` | The host with a window: Metal, vsync by display link, mouse and trackpad |
| `measure.h`, `measure.py`, `bench_app.dart` | The measurements, and the app that loads the framework |

The engine's headers are unchanged. `engine.py` leaves 13 of the engine's objects
out of the link: 10 of `runtime/` and 3 of tonic.

Three choices carry it:

- **The host runs inside a Dart export.** The UI thread is then always inside a
  call when C++ talks to Dart, so no callback ends by running timers (see
  `../threads-experiment`).
- **Platform and UI are one thread**, as on macOS by default. The host gives the
  engine its task runner and runs the tasks.
- **A timer is a task of the UI thread.** The engine drains microtasks after each
  task; the drain then posts a task for the next timer.

The `dartc` of this branch gained `nextTimer()` and 11 more
of the hooks of `dart:ui`, for 15 of 19.

One bug was in this code and is fixed. The first version compared posting times
that were computed anew on each call, so duplicate tasks piled up: 1,193 tasks
posted and 25 waiting for a timer that ticked 60 times. It now compares the
timer's due time: 340 posted and 13 waiting, and still 13 waiting at 300 ticks.

## What it does not do

- **One engine in a process, started once.** The app library has one heap, so
  there is no second engine, spawned engine or hot restart.
- `main` only: no other entry point, and no arguments to it.
- Deferred loading, platform isolates and the development tools are absent.
- 34 VM calls still stop the program, naming themselves. No run reached one.
- Four hooks are missing, among them `_onError`: what an uncaught error does is
  not tried.

Not tried: keyboard input, plugins and their channels, the network, a UI thread
apart from the platform thread, images and shaders, and other machines.

## The list that came before

`sh list.sh` links the same kind of host against the engine without the VM,
using step 2's glue alone, and lists what is missing: 107 symbols
(`missing.txt`). 72 were used only by the files since written anew.

## A network request

2027-01-02. `network_app.dart` fetches from `server.py` on this Mac after one
click, and the window is then left alone (`window --shots <folder> --click 12`).

Before: on dartc the reply was handled only as the window shut down. dartc
waits for sockets with a kqueue that it looks at when asked, and only a timer
made this host ask.

Now `runtime/tonic.cc` watches that kqueue from the run loop of the UI thread
and posts a task that calls `runDueEvents`. dartc's copy gained two getters for
it in `system/poller.dart` (`hostedQueue`, `isQueueStale`), which `dart:ui`
passes on. A look is a task of its own, so no callback runs between the two
halves of a frame.

Two fetches (by number and by name) and one of 8 MiB arrive at the times they
do on the VM, and CPU time shows no busy loop. A refused connection is a
`SocketException` on both, worded differently: the VM says `Connection
refused` with a local port, dartc `Cannot connect` with the port asked for. The
six widget screens are unchanged.

macOS only. Not tried: messages from other isolates, file and process events.

Later the same day `network_app.dart` also did HTTPS (a certificate that
`server.py` makes, and a public site against the system's trust), a WebSocket and
`Image.network`, and with `SPIN=1` all of it while a spinner turned. All arrive
at the times they do on the VM, and the screens match. The picture needed four
fixes in the glue, none in dartc itself:

- Errors thrown into a callback of the engine were dropped in silence. The file
  that installs the engine's reporter is one this shell leaves out;
  `runtime/vm.cc` has it now, and `vm.cc` gained `Dart_ToString` for it.
- `Dart_TypeVoid` was missing. It gives `true`: `_futurize` of dart:ui takes a
  null for a failure, and the future then never completes.
- `Dart_New` refused every class. It makes `_Image` now.
- A closure of three arguments, the callback of a decoded frame, was refused.

Still missing in the glue: the other calls that stop the program by name, other
classes the engine may create, and other numbers of arguments.

