// A list of 10,000 rows of text, scrolled a little for each frame: every new
// row is a new string and a new paragraph. host.c drives it.
import 'dart:ffi';
import 'dart:nativewrappers';

import 'package:dartc/interop.dart';
import 'package:flutter/widgets.dart';
import 'package:ui/ui.dart' as ui;

import 'host_link.dart';

final scroll = ScrollController();
double offset = 0;

@Export<Void Function()>(symbol: 'poc_start')
void start() {
  connect();
  ui.hostAddView(400, 300);
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: const Color(0xFFFFFFFF),
        child: ListView.builder(
          controller: scroll,
          itemCount: 10000,
          itemExtent: 30,
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsets.all(6),
            child: Text(
              'Row $index of a long list, item number ${index * 7}',
              style: const TextStyle(color: Color(0xFF212121), fontSize: 15),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Scrolls on by 8 pixels, and back to the top near the end.
@Export<Void Function()>(symbol: 'poc_tap')
void next() {
  offset = offset > 290000 ? 0 : offset + 8;
  scroll.jumpTo(offset);
}

@Export<Void Function(Int64, Int64)>(symbol: 'poc_frame')
void frame(int microseconds, int number) {
  ui.hostBeginFrame(microseconds, number);
  ui.hostDrawFrame();
}

/// Calling this keeps every export from waiting for the timers of scrolling.
@Export<Int64 Function()>(symbol: 'poc_run')
int run() => runDueEvents();
