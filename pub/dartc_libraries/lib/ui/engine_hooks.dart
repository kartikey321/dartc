// For the experiment that runs Flutter's engine with dartc. The engine's C++
// reads, sets and calls private members of dart:ui by name.
part of dart.ui;

/// A function of dart:ui that the engine calls with any number of arguments.
class EngineHook {
  EngineHook(this.run);
  final void Function(List<Object?> arguments) run;
}

/// What `Dart_GetField` of dart:ui gives. Only what a first frame needs: the
/// other hooks read as null until something calls them.
Object? engineGetField(String name) => switch (name) {
  '_addView' => EngineHook(
    (a) => _addView(
      a[0] as int,
      a[1] as double,
      a[2] as double,
      a[3] as double,
      a[4] as double,
      a[5] as double,
      a[6] as double,
      a[7] as double,
      a[8] as double,
      a[9] as double,
      a[10] as double,
      a[11] as double,
      a[12] as double,
      a[13] as double,
      a[14] as double,
      a[15] as double,
      a[16] as double,
      a[17] as List<double>,
      a[18] as List<int>,
      a[19] as List<int>,
      a[20] as int,
      a[21] as double,
      a[22] as double,
      a[23] as double,
      a[24] as double,
      a[25] as double,
      a[26] as double,
      a[27] as double,
      a[28] as double,
    ),
  ),
  // The VM runs microtasks between the two halves of a frame, and a callback
  // that Dart code is waiting on does not.
  '_beginFrame' => EngineHook((a) {
    _beginFrame(a[0] as int, a[1] as int);
    runTasks();
  }),
  '_drawFrame' => EngineHook((a) => _drawFrame()),
  '_dispatchPointerDataPacket' => EngineHook(
    (a) => _dispatchPointerDataPacket(a[0] as ByteData),
  ),
  '_updateWindowMetrics' => EngineHook(
    (a) => _updateWindowMetrics(
      a[0] as int,
      a[1] as double,
      a[2] as double,
      a[3] as double,
      a[4] as double,
      a[5] as double,
      a[6] as double,
      a[7] as double,
      a[8] as double,
      a[9] as double,
      a[10] as double,
      a[11] as double,
      a[12] as double,
      a[13] as double,
      a[14] as double,
      a[15] as double,
      a[16] as double,
      a[17] as List<double>,
      a[18] as List<int>,
      a[19] as List<int>,
      a[20] as int,
      a[21] as double,
      a[22] as double,
      a[23] as double,
      a[24] as double,
      a[25] as double,
      a[26] as double,
      a[27] as double,
      a[28] as double,
    ),
  ),
  '_removeView' => EngineHook((a) => _removeView(a[0] as int)),
  '_setEngineId' => EngineHook((a) => _setEngineId(a[0] as int)),
  '_updateDisplays' => EngineHook(
    (a) => _updateDisplays(
      a[0] as List<int>,
      a[1] as List<double>,
      a[2] as List<double>,
      a[3] as List<double>,
      a[4] as List<double>,
    ),
  ),
  '_updateLocales' => EngineHook((a) => _updateLocales(a[0] as List<String>)),
  '_updateUserSettingsData' => EngineHook(
    (a) => _updateUserSettingsData(a[0] as String),
  ),
  '_updateInitialLifecycleState' => EngineHook(
    (a) => _updateInitialLifecycleState(a[0] as String),
  ),
  '_updateSemanticsEnabled' => EngineHook(
    (a) => _updateSemanticsEnabled(a[0] as bool),
  ),
  '_updateAccessibilityFeatures' => EngineHook(
    (a) => _updateAccessibilityFeatures(a[0] as int),
  ),
  '_dispatchPlatformMessage' => EngineHook(
    (a) => _dispatchPlatformMessage(
      a[0] as String,
      a[1] as ByteData?,
      a[2] as int,
    ),
  ),
  '_reportTimings' => EngineHook((a) => _reportTimings(a[0] as List<int>)),
  _ => null,
};

/// How often the collector has run, young collections and full ones.
int engineCollections() => collections();

/// For the engine's queue of microtasks, which `dartc` keeps itself.
void engineRunMicrotasks() => runTasks();

/// When the next timer is due and the nanoseconds left, or null.
({int due, int left})? engineNextTimer() => nextTimer();

/// What C++ threw during the native that is running. The VM does not come back
/// from `Dart_ThrowException`. Here the native goes on and returns, as all of
/// the engine's do right after it, and its caller throws then.
Object? _thrownByEngine;

void engineThrowLater(Object exception) => _thrownByEngine ??= exception;

/// For after a native that can throw.
void _throwFromEngine() {
  final thrown = _thrownByEngine;
  if (thrown == null) return;
  _thrownByEngine = null;
  throw thrown;
}

/// `dartc` ends a program at the first error that nothing caught. An app goes
/// on: the error goes to `PlatformDispatcher.onError`, and else is printed, as
/// the engine has it with the VM.
void engineSetUp() {
  // The engine gives `dart:io` its rule for plain HTTP. Its setting, which
  // this host does not read, allows it to every host by default.
  httpConnectionHook = _getHttpConnectionHookClosure(true);
  onUncaughtError = (error, trace) {
    final handled =
        PlatformDispatcher.instance.onError?.call(error, trace) ?? false;
    if (!handled) print('Unhandled Exception: $error\n$trace');
    return true;
  };
}

/// For `Dart_New`: the engine makes an object of dart:ui and then gives it its
/// peer. Only the classes that it has asked for so far are here.
Object engineConstruct(String name) => switch (name) {
  '_Image' => _Image._(),
  _ => throw UnsupportedError('the engine cannot yet make a $name'),
};

/// The queue that the host watches for sockets and the like.
int engineEventQueue() => hostedQueue;

/// Whether that queue is behind on what is waited for.
bool engineHasNewWaits() => isQueueStale;

/// What `Dart_SetField` of dart:ui sets.
void engineSetField(String name, Object? value) {
  switch (name) {
    case '_implicitViewId':
      _implicitViewId = value as int?;
    case '_impellerEnabled':
      _impellerEnabled = value as bool;
    default:
      throw ArgumentError.value(name, 'name', 'the engine sets no such field');
  }
}

var _roomAtNotice = -1, _allocatedBetween = 0, _pause = 0;
var _inChunks = false;
// Only stored to, so that the object made for it cannot be left out.
// ignore: unused_element
Object? _newest;

/// At the engine's notice that it is idle for [microseconds], collects now if
/// new objects would likely run out of room before the next notice and the
/// pause would likely fit. As the Dart VM does, but by what recent frames took.
bool engineIdleCollect(int microseconds) {
  var told = youngRoom();
  final inChunks = told >= 0;
  var room = inChunks ? told : -1 - told;
  if (inChunks != _inChunks) {
    // The two are measured differently.
    _inChunks = inChunks;
    _roomAtNotice = -1;
    _allocatedBetween = 0;
  }
  if (_roomAtNotice >= 0) {
    // The most of late, which a quiet frame lowers only slowly.
    final taken = _roomAtNotice - room;
    final before = _allocatedBetween - (_allocatedBetween >> 3);
    _allocatedBetween = taken > before ? taken : before;
  }
  _roomAtNotice = room;
  if (room > _allocatedBetween + (_allocatedBetween >> 1)) return false;
  if (_pause > microseconds) {
    // Forget a long pause bit by bit, or none would be tried again.
    _pause -= _pause >> 4;
    return false;
  }
  final count = collections(), start = monotonicNanoseconds();
  closeYoungRoom();
  for (var i = 0; i < 1000 && collections() == count; i++) {
    _newest = Object();
  }
  _newest = null;
  if (collections() == count) return false;
  final pause = (monotonicNanoseconds() - start) ~/ 1000;
  final before = _pause - (_pause >> 3);
  _pause = pause > before ? pause : before;
  told = youngRoom();
  _inChunks = told >= 0;
  _roomAtNotice = _inChunks ? told : -1 - told;
  return true;
}
