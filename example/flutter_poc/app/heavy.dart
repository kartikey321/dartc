// A screen of 1000 widgets, all of which are built and laid out again for each
// frame. host.c drives it.
import 'dart:ffi';

import 'package:dartc/interop.dart';
import 'package:flutter/widgets.dart';
import 'package:ui/ui.dart' as ui;

import 'host_link.dart';

final grid = GlobalKey<GridState>();

class Grid extends StatefulWidget {
  const Grid({super.key});

  @override
  State<Grid> createState() => GridState();
}

class GridState extends State<Grid> {
  int round = 0;

  void next() => setState(() => round++);

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Wrap(
      children: [
        for (var i = 0; i < 1000; i++)
          Container(
            width: (i + round).isEven ? 10 : 9,
            height: 10,
            color: (i + round).isEven
                ? const Color(0xFFFF9800)
                : const Color(0xFF2196F3),
          ),
      ],
    ),
  );
}

@Export<Void Function()>(symbol: 'poc_start')
void start() {
  connect();
  ui.hostAddView(400, 300);
  runApp(Grid(key: grid));
}

@Export<Void Function()>(symbol: 'poc_tap')
void tap() => grid.currentState!.next();

@Export<Void Function(Int64, Int64)>(symbol: 'poc_frame')
void frame(int microseconds, int number) {
  ui.hostBeginFrame(microseconds, number);
  ui.hostDrawFrame();
}
