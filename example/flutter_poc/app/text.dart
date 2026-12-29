// An app of text: styles, wrapping, alignment, ellipsis, other scripts and a
// label that changes on a tap. host.c drives it.
import 'dart:ffi';

import 'package:dartc/interop.dart';
import 'package:flutter/widgets.dart';
import 'package:ui/ui.dart' as ui;

import 'host_link.dart';

final page = GlobalKey<PageState>();

const ink = Color(0xFF212121);
const body = TextStyle(color: ink, fontSize: 15);

class Page extends StatefulWidget {
  const Page({super.key});

  @override
  State<Page> createState() => PageState();
}

class PageState extends State<Page> {
  int taps = 0;

  void tap() => setState(() => taps++);

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: const Color(0xFF2196F3),
            padding: const EdgeInsets.all(12),
            child: const Text(
              'Flutter text on dartc',
              style: TextStyle(
                color: Color(0xFFFFFFFF),
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(10),
            child: Text(
              'This paragraph is longer than one line, so the engine has to '
              'wrap it, and the column below it moves down to make room.',
              style: body,
            ),
          ),
          const Spans(),
          const Padding(
            padding: EdgeInsets.all(10),
            child: Text(
              'Accents é ü ñ, Hindi नमस्ते, Japanese こんにちは, emoji 🎉',
              style: body,
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'Only one line is allowed here, so whatever does not fit at the '
              'end is cut off.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: body,
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                'Tapped $taps ${taps == 1 ? 'time' : 'times'}',
                style: const TextStyle(color: ink, fontSize: 28),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// One paragraph of spans, each with a style of its own.
class Spans extends StatelessWidget {
  const Spans({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 10),
    child: Text.rich(
      TextSpan(
        style: body,
        children: [
          TextSpan(text: 'Spans can be '),
          TextSpan(
            text: 'bold',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: ', '),
          TextSpan(
            text: 'italic',
            style: TextStyle(fontStyle: FontStyle.italic),
          ),
          TextSpan(text: ', '),
          TextSpan(
            text: 'red',
            style: TextStyle(color: Color(0xFFD32F2F)),
          ),
          TextSpan(text: ' or '),
          TextSpan(text: 'large', style: TextStyle(fontSize: 24)),
          TextSpan(text: '.'),
        ],
      ),
    ),
  );
}

@Export<Void Function()>(symbol: 'poc_start')
void start() {
  connect();
  ui.hostAddView(400, 300);
  runApp(Page(key: page));
}

@Export<Void Function()>(symbol: 'poc_tap')
void tap() => page.currentState!.tap();

@Export<Void Function(Int64, Int64)>(symbol: 'poc_frame')
void frame(int microseconds, int number) {
  ui.hostBeginFrame(microseconds, number);
  ui.hostDrawFrame();
}
