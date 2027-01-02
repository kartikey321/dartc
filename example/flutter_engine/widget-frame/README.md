# A screen of Flutter widgets on dartc

2027-01-02, macOS ARM64, engine `ae9b586f34a`, our compiler `765cd68b`.

`sh run.sh` draws `app.dart` (an app bar, text, a button and a list, Material 3,
400x600) with the Dart VM and with dartc, and compares the pictures. **They are
byte for byte the same**, 30 runs of 30 on the dartc side.

## Taps and scrolls

`sh touch.sh` sends the touches of `script.h` to both and saves a picture for each
step: the start, a tap caught halfway through its ripple, the tapped button, a
drag, a fling caught in motion and where it ends. Both hosts set the time of
every frame (`vm_host.c` is the VM's). **All six pictures are byte for byte the
same**, 20 runs of 20 on each side. Each step after the first draws as many
frames on both; at the start the VM draws one more, having its view only after
`main`.

The first run needed four things of `../engine-dartc`:

- the touch hook of `dart:ui`, and the shell's conversion of raw touches;
- external typed data, which the engine uses for a packet of eight touches;
- closures with 7 arguments, and 9: a tap asks the text which glyph it hit;
- painting as the engine's rasterizer does. `LayerTree::Flatten` does not put
  pictures on whole pixels, so the flung list was 1 px lower than the VM's,
  though every scroll position was the same.

None of the four was a fault of dartc.

## What the first frame needed

The dartc side is `../engine-dartc`. Compared with the `dart:ui` screen it needed:

- a loop in the host, since `runApp` builds the screen from a timer
  (`runDueEvents` of `dart:nativewrappers`, which our branch added in
  defb625c; upstream dartc has no such call);
- the view before `main`, microtasks between the two halves of a frame, and an
  empty reply to platform messages;
- two fixes in the compiler:

| Bug | Reproduction | On upstream |
| --- | --- | --- |
| A class with an extension type as a type argument of a supertype is not that type at run time. Every list row was 4 px short: `RenderBox` baselines read as null | `../flutter-findings/extension-type-return.dart` | Yes, `830fca2c` gives wrong values with no error; reported as medz/dartc#1154 |
| In a library, a handle deleted by a finalizer during collection runs the event loop in the middle of the running Dart code. A frame was drawn during the build | `../flutter-findings/finalizer-runs-loop/` | Not reachable: libraries cannot use the API; noted on medz/dartc#1020 |

With the fixes, the 166 programs of `test/programs` and `test/objects` give their
expected output. The rest of the compiler's tests have not been run.
