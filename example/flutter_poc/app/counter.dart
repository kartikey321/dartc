// An ordinary Flutter app of widgets, with the few exports that the stand-in
// host calls.
import 'dart:ffi';

import 'package:dartc/interop.dart';
import 'package:flutter/widgets.dart';
import 'package:ui/ui.dart' as ui;

import 'host_link.dart';

export 'host_link.dart' show connect;

final counter = GlobalKey<CounterState>();

class Counter extends StatefulWidget {
  const Counter({super.key});

  @override
  State<Counter> createState() => CounterState();
}

class CounterState extends State<Counter> {
  int count = 1;

  void increment() => setState(() => count = count % 5 + 1);

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFFF5F5F5),
      child: Column(
        children: [
          Container(height: 56, color: const Color(0xFF2196F3)),
          Expanded(
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < count; i++)
                    Container(
                      width: 48,
                      height: 48,
                      margin: const EdgeInsets.all(8),
                      color: const Color(0xFFFF9800),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

@Export<Void Function()>(symbol: 'poc_start')
void start() {
  connect();
  try {
    print('adding the view');
    ui.hostAddView(400, 300);
    print('running the app');
    runApp(const Center(child: SizedBox.expand(child: Demo())));
    print('the app runs');
  } catch (error, stack) {
    print('$error\n$stack');
  }
}

class Demo extends StatelessWidget {
  const Demo({super.key});

  @override
  Widget build(BuildContext context) => Counter(key: counter);
}

/// What a tap would do.
@Export<Void Function()>(symbol: 'poc_tap')
void tap() => counter.currentState!.increment();

@Export<Void Function(Int64, Int64)>(symbol: 'poc_frame')
void frame(int microseconds, int number) {
  ui.hostBeginFrame(microseconds, number);
  ui.hostDrawFrame();
}
