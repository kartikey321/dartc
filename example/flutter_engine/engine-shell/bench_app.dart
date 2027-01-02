// A load for the framework: a click starts rebuilding 1,000 boxes each frame,
// and another 200 texts that change.
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

void main() => runApp(
  const MaterialApp(debugShowCheckedModeBanner: false, home: Bench()),
);

class Bench extends StatefulWidget {
  const Bench({super.key});

  @override
  State<Bench> createState() => _BenchState();
}

class _BenchState extends State<Bench> with SingleTickerProviderStateMixin {
  late final Ticker ticker = createTicker((_) => setState(() => frame++));
  var load = 0;
  var frame = 0;

  void next() => setState(() {
    load++;
    if (!ticker.isActive) ticker.start();
  });

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  Widget box(int i) => SizedBox(
    width: 10.0 + (frame + i) % 3,
    height: 10,
    child: ColoredBox(color: Color(0xff000000 | ((frame + i) * 4099))),
  );

  Widget text(int i) =>
      SizedBox(width: 40, height: 16, child: Text('${frame + i}'));

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: next,
    child: Scaffold(
      body: switch (load) {
        0 => const Center(child: Text('waiting')),
        1 => Wrap(children: [for (var i = 0; i < 1000; i++) box(i)]),
        _ => Wrap(children: [for (var i = 0; i < 200; i++) text(i)]),
      },
    ),
  );
}
