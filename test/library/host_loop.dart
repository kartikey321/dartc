import 'dart:async';
import 'dart:ffi';
import 'dart:nativewrappers';

import 'package:dartc/interop.dart';

/// Returns before the timer is due, as the host has a loop of its own.
@Export<Void Function(Int32)>(symbol: 'loop_start')
void start(int milliseconds) {
  Timer(Duration(milliseconds: milliseconds), () => print('timer'));
  scheduleMicrotask(() => print('microtask'));
}

@Export<Int64 Function()>(symbol: 'loop_turn')
int turn() => runDueEvents();
