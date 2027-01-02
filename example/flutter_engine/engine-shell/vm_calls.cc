// The VM calls that the shell makes and lib/ui alone did not.
#include <dlfcn.h>

#include "flutter/fml/time/time_point.h"
#include "third_party/dart/runtime/include/dart_api.h"
#include "third_party/dart/runtime/include/dart_tools_api.h"

int64_t Dart_TimelineGetMicros() {
  return fml::TimePoint::Now().ToEpochDelta().ToMicroseconds();
}
// dartc's library decides whether to collect now. A host that measures takes
// the notice itself (gc_stats.h).
extern "C" int32_t engineIdleCollect(int64_t microseconds);

void Dart_NotifyIdle(int64_t deadline) {
  static auto host = reinterpret_cast<void (*)(int64_t)>(
      dlsym(RTLD_DEFAULT, "IdleNotice"));
  if (host) {
    host(deadline);
  } else {
    engineIdleCollect(deadline - Dart_TimelineGetMicros());
  }
}
