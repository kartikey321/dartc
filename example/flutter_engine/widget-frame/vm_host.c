// Runs the app in the engine with the Dart VM, sends the touches of script.h and
// saves a picture for each step. The host sets the time of every frame.
//
//   vm_host <app.so> <icudtl.dat> <assets> <out folder> <width> <height>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>

#include "flutter_embedder.h"
#include "../engine-frame/save_png.h"
#include "script.h"

static atomic_intptr_t baton;
static atomic_int presented;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static void* last;
static size_t last_row_bytes, last_height;
static FlutterEngine engine;
static uint64_t clock_base;
static int frames;

static void OnVsync(void* user_data, intptr_t new_baton) {
  atomic_store(&baton, new_baton);
}

static bool Present(void* user_data, const void* pixels, size_t row_bytes,
                    size_t height) {
  pthread_mutex_lock(&lock);
  last = realloc(last, row_bytes * height);
  memcpy(last, pixels, row_bytes * height);
  last_row_bytes = row_bytes;
  last_height = height;
  pthread_mutex_unlock(&lock);
  atomic_fetch_add(&presented, 1);
  return true;
}

static void Log(const char* tag, const char* message, void* user_data) {
  printf("dart: %s\n", message);
}

static void Pump(double seconds) {
  CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

static double Now(void) { return FlutterEngineGetCurrentTime() / 1e9; }

// Draws one frame if the engine waits for one.
static bool Frame(void) {
  intptr_t waiting = atomic_exchange(&baton, 0);
  if (!waiting) return false;
  int before = atomic_load(&presented);
  // In the past, so that the engine runs the frame at once.
  uint64_t target = clock_base + FrameMicroseconds(++frames) * 1000;
  FlutterEngineOnVsync(engine, waiting, target - 16667000, target);
  for (double end = Now() + 1; atomic_load(&presented) == before && Now() < end;)
    Pump(0.001);
  return true;
}

static void Send(int step) {
  static const FlutterPointerPhase kPhase[] = {kAdd, kDown, kMove, kUp, kRemove};
  FlutterPointerEvent events[32];
  for (int i = 0; i < kSteps[step].count; i++) {
    Touch touch = kSteps[step].touches[i];
    events[i] = (FlutterPointerEvent){
        .struct_size = sizeof(FlutterPointerEvent),
        .phase = kPhase[touch.phase],
        .timestamp = TouchMicroseconds(step, touch.ms),
        .x = touch.x,
        .y = touch.y,
        .device_kind = kFlutterPointerDeviceKindTouch};
  }
  FlutterEngineSendPointerEvent(engine, events, kSteps[step].count);
  Pump(0.05);
}

int main(int argc, char** argv) {
  if (argc != 7) {
    fprintf(stderr, "usage: vm_host app.so icudtl.dat assets out width height\n");
    return 2;
  }
  setvbuf(stdout, NULL, _IONBF, 0);
  FlutterEngineAOTDataSource source = {
      .type = kFlutterEngineAOTDataSourceTypeElfPath, .elf_path = argv[1]};
  FlutterEngineAOTData aot = NULL;
  if (FlutterEngineCreateAOTData(&source, &aot) != kSuccess) return 1;
  FlutterRendererConfig renderer = {
      .type = kSoftware,
      .software = {.struct_size = sizeof(FlutterSoftwareRendererConfig),
                   .surface_present_callback = Present}};
  FlutterProjectArgs args = {.struct_size = sizeof(FlutterProjectArgs),
                             .icu_data_path = argv[2],
                             .assets_path = argv[3],
                             .aot_data = aot,
                             .vsync_callback = OnVsync,
                             .log_message_callback = Log};
  clock_base = FlutterEngineGetCurrentTime() - 100000000000ULL;
  if (FlutterEngineRun(FLUTTER_ENGINE_VERSION, &renderer, &args, NULL,
                       &engine) != kSuccess) {
    return 1;
  }
  FlutterWindowMetricsEvent metrics = {
      .struct_size = sizeof(FlutterWindowMetricsEvent),
      .width = atoi(argv[5]),
      .height = atoi(argv[6]),
      .pixel_ratio = 1};
  FlutterEngineSendWindowMetricsEvent(engine, &metrics);

  for (int step = 0; step < kStepCount; step++) {
    int first = frames;
    if (kSteps[step].count) Send(step);
    double quiet = Now() + 1;
    while (kSteps[step].frames ? frames - first < kSteps[step].frames &&
                                     Now() < quiet
                               : Now() < quiet) {
      Pump(0.005);
      if (Frame()) quiet = Now() + 1;
    }
    char path[1024];
    snprintf(path, sizeof(path), "%s/%s.png", argv[4], kSteps[step].picture);
    pthread_mutex_lock(&lock);
    bool saved = last && SavePng(path, last, last_row_bytes, last_height);
    pthread_mutex_unlock(&lock);
    printf("%s: %d frames%s\n", kSteps[step].picture, frames - first,
           saved ? "" : ", NOT SAVED");
  }
  FlutterEngineShutdown(engine);
  FlutterEngineCollectAOTData(aot);
  return 0;
}
