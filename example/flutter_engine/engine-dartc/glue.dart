// The app library of step 2: the same app that the VM ran, and what host.cc
// enters it by.
import 'dart:ffi';
import 'dart:nativewrappers';

import 'package:dartc/ffi.dart';

// Written by build.sh: it exports the app to draw.
import 'build/app_under_test.dart' as app;
import 'connect.dart';

@Native<Void Function()>(symbol: 'host_setup')
external void _setup();
@Native<Void Function()>(symbol: 'host_frame')
external void _frame();
@Native<Void Function()>(symbol: 'host_touch')
external void _touch();
@Native<Void Function()>(symbol: 'host_tasks')
external void _tasks();

// C++ talks to Dart from inside one of these. A callback from outside any call
// would end by running the timers that are due (see ../threads-experiment).
// Each ends by running what `dartc` has due: microtasks, and timers of now.

@Export<Void Function()>()
void engineRun() {
  connect();
  _setup();
  app.main();
}

/// One turn of the host's loop: what the engine has posted, then the timers.
/// Gives the nanoseconds until the next timer, 0 if one is due, or -1.
@Export<Int64 Function()>()
int engineTurn() {
  _tasks();
  return runDueEvents();
}

@Export<Void Function()>()
void engineFrame() => _frame();

@Export<Void Function()>()
void engineTouch() => _touch();
