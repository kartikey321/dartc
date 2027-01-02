// A screen that fills in as microtasks and timers run, in the order they run.
import 'dart:async';

import 'package:flutter/material.dart';

void main() => runApp(
  const MaterialApp(debugShowCheckedModeBanner: false, home: Waiting()),
);

class Waiting extends StatefulWidget {
  const Waiting({super.key});

  @override
  State<Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<Waiting> {
  final lines = <String>[];

  void note(String line) => setState(() => lines.add(line));

  @override
  void initState() {
    super.initState();
    Timer(Duration.zero, () => note('a timer of no time'));
    scheduleMicrotask(() => note('a microtask'));
    Future<void>.delayed(
      const Duration(milliseconds: 350),
      () => note('after 350 ms'),
    );
    var ticks = 0;
    Timer.periodic(const Duration(milliseconds: 100), (timer) {
      note('tick ${++ticks}');
      if (ticks == 3) timer.cancel();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(children: [for (final line in lines) Text(line)]),
    ),
  );
}
