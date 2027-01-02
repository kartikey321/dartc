import 'dart:ui';

void main() {
  final dispatcher = PlatformDispatcher.instance;
  dispatcher.onDrawFrame = draw;
  dispatcher.onMetricsChanged = dispatcher.scheduleFrame;
  dispatcher.scheduleFrame();
}

void draw() {
  final view = PlatformDispatcher.instance.implicitView!;
  final size = view.physicalSize;
  if (size.isEmpty) return;

  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
  canvas.drawRect(
    const Rect.fromLTWH(20, 20, 100, 60),
    Paint()..color = const Color(0xFFFF0000),
  );
  canvas.drawCircle(
    const Offset(200, 50),
    32,
    Paint()..color = const Color(0xFF0000FF),
  );
  final gradient = Paint()
    ..shader = Gradient.linear(const Offset(20, 100), const Offset(300, 100), [
      const Color(0xFF00C853),
      const Color(0xFFFFD600),
    ]);
  canvas.drawRRect(
    RRect.fromLTRBR(20, 100, 300, 130, const Radius.circular(15)),
    gradient,
  );

  final builder = ParagraphBuilder(ParagraphStyle(fontSize: 22))
    ..pushStyle(TextStyle(color: const Color(0xFF000000)))
    ..addText('Drawn by the engine: Skia text 123');
  final paragraph = builder.build()
    ..layout(ParagraphConstraints(width: size.width - 40));
  canvas.drawParagraph(paragraph, const Offset(20, 150));

  final scene = SceneBuilder()..addPicture(Offset.zero, recorder.endRecording());
  view.render(scene.build());
}
