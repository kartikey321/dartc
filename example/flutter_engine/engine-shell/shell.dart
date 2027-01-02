// The app library for the engine's own shell: the app, the Dart functions
// behind the VM's C interface, and what the engine enters by without a VM.
import 'dart:async';
import 'dart:ffi';
import 'dart:nativewrappers';
import 'dart:ui' as ui;

import 'package:dartc/ffi.dart';

import '../engine-dartc/connect.dart';
// Written by build.sh: it exports the app to draw.
import 'build/app_under_test.dart' as app;

@Native<Int32 Function(Int32, Pointer<Pointer<Uint8>>)>(symbol: 'host_main')
external int _hostMain(int argc, Pointer<Pointer<Uint8>> argv);

// The whole host runs inside this call, so the engine's UI thread, which is the
// host's main thread, is inside one whenever C++ talks to Dart. No callback
// then ends by running timers (see ../threads-experiment).
@Export<Int32 Function(Int32, Pointer<Pointer<Uint8>>)>()
int engineHost(int argc, Pointer<Pointer<Uint8>> argv) {
  connect();
  return _hostMain(argc, argv);
}

@Export<Void Function()>()
void engineLaunch() => Timer.run(app.main);

/// For the frame trace: how often the collector has run.
@Export<Int64 Function()>()
int engineCollections() => ui.engineCollections();

/// Collects in the engine's idle time if it is nearly due. Gives one if it did.
@Export<Int32 Function(Int64)>()
int engineIdleCollect(int microseconds) =>
    ui.engineIdleCollect(microseconds) ? 1 : 0;

@Export<Void Function()>()
void engineMicrotasks() => ui.engineRunMicrotasks();

/// Gives when the next timer is due, and in [left] the nanoseconds until then,
/// or -1 if there is none.
@Export<Int64 Function(Pointer<Int64>)>()
int engineNextTimer(Pointer<Int64> left) {
  final next = ui.engineNextTimer();
  if (next == null) return -1;
  left.value = next.left;
  return next.due;
}

/// For a host that waits for sockets and the like itself.
@Export<Int32 Function()>()
int engineEventQueue() => ui.engineEventQueue();

@Export<Int32 Function()>()
int engineHasNewWaits() => ui.engineHasNewWaits() ? 1 : 0;

/// Runs what is due: timers, and what has come in.
@Export<Void Function()>()
void engineTimers() {
  runDueEvents();
}
