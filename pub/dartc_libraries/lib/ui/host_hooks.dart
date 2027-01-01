// Added for the proof of concept. Flutter's engine calls private functions of
// dart:ui by name, which a host of a dartc library cannot do, so these public
// ones pass on to them. The one other change is the lifecycle state, which has a
// value before an engine reports one.
part of dart.ui;

void hostAddView(double width, double height, [double devicePixelRatio = 1]) {
  _implicitViewId = 0;
  _updateInitialLifecycleState('AppLifecycleState.resumed');
  _updateDisplays([0], [width], [height], [devicePixelRatio], [60]);
  _addView(
    0,
    devicePixelRatio,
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

/// For a test engine that reads no shaders: gives [program] what loading one
/// would. Every float input below [floats] is taken, there are no images, and
/// the inputs that can be looked up by name are [uniforms], in their order.
void hostPretendShader(
  FragmentProgram program,
  int floats,
  List<Map<String, Object>> uniforms,
) {
  program._uniformFloatCount = floats;
  program._samplerCount = 0;
  program._uniformInfo = uniforms;
}
