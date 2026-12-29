// What a real app does beyond rebuilding: taps, animations, work that waits and
// long lists. features_host.c drives it.
import 'dart:ffi';
import 'dart:nativewrappers';

import 'package:dartc/interop.dart';
import 'package:flutter/widgets.dart';
import 'package:ui/ui.dart' as ui;

import 'counter.dart' as app;

final screen = GlobalKey<ScreenState>();
final scroll = ScrollController();
int taps = 0;

class Screen extends StatefulWidget {
  const Screen({super.key});

  @override
  State<Screen> createState() => ScreenState();
}

class ScreenState extends State<Screen> with SingleTickerProviderStateMixin {
  late final AnimationController grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  Color box = const Color(0xFF2196F3);

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Column(
      children: [
        GestureDetector(
          onTap: () {
            taps++;
            grow.forward(from: 0);
          },
          child: AnimatedBuilder(
            animation: grow,
            builder: (context, child) => Container(
              width: 100 + 200 * grow.value,
              height: 60,
              color: box,
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: scroll,
            itemCount: 10000,
            itemExtent: 40,
            itemBuilder: (context, index) => Container(
              margin: const EdgeInsets.all(4),
              color: index.isEven
                  ? const Color(0xFFFF9800)
                  : const Color(0xFF4CAF50),
            ),
          ),
        ),
      ],
    ),
  );

  Future<void> later(int milliseconds) async {
    await Future<void>.delayed(Duration(milliseconds: milliseconds));
    setState(() => box = const Color(0xFFE91E63));
  }
}

/// The host's turn for timers and futures. Calling runDueEvents anywhere in the
/// library is what keeps its exports from waiting for them.
@Export<Int64 Function()>(symbol: 'features_run')
int run() => runDueEvents();

@Export<Void Function()>(symbol: 'features_start')
void start() {
  app.connect();
  ui.hostAddView(400, 300);
  runApp(Screen(key: screen));
}

/// What the engine hands over for one finger.
@Export<Void Function(Int32, Double, Double, Int64)>(symbol: 'features_pointer')
void pointer(int down, double x, double y, int microseconds) {
  ui.PlatformDispatcher.instance.onPointerDataPacket!(
    ui.PointerDataPacket(
      data: [
        ui.PointerData(
          viewId: 0,
          timeStamp: Duration(microseconds: microseconds),
          change: down == 1 ? ui.PointerChange.down : ui.PointerChange.up,
          kind: ui.PointerDeviceKind.touch,
          pointerIdentifier: 1,
          physicalX: x,
          physicalY: y,
        ),
      ],
    ),
  );
}

@Export<Int32 Function()>(symbol: 'features_taps')
int tapCount() => taps;

@Export<Void Function(Double)>(symbol: 'features_scroll')
void scrollTo(double offset) => scroll.jumpTo(offset);

@Export<Void Function(Int32)>(symbol: 'features_later')
void later(int milliseconds) => screen.currentState!.later(milliseconds);
