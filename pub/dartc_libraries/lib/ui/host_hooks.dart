// Added for the proof of concept. Flutter's engine calls private functions of
// dart:ui by name, which a host of a dartc library cannot do, so these public
// ones pass on to them. The one other change is the lifecycle state, which has a
// value before an engine reports one.
part of dart.ui;

void hostAddView(double width, double height) {
  _implicitViewId = 0;
  _updateInitialLifecycleState('AppLifecycleState.resumed');
  _updateDisplays([0], [width], [height], [1], [60]);
  _addView(
    0,
    1,
    width,
    height,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    0,
    8,
    const [],
    const [],
    const [],
    0,
    width,
    width,
    height,
    height,
    0,
    0,
    0,
    0,
  );
}

void hostBeginFrame(int microseconds, int number) =>
    _beginFrame(microseconds, number);

void hostDrawFrame() => _drawFrame();
