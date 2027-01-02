// Runs an app in the engine with no window, and saves the first frame as a PNG.
//
//   host <app.so> <icudtl.dat> <assets folder> <frame.png> <width> <height>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>

#include "flutter_embedder.h"
#include "save_png.h"

static const char* output_path;
static atomic_int frames;

static bool Present(void* user_data, const void* pixels, size_t row_bytes,
                    size_t height) {
  if (atomic_load(&frames) == 0 && SavePng(output_path, pixels, row_bytes, height)) {
    atomic_fetch_add(&frames, 1);
  }
  return true;
}

static void Log(const char* tag, const char* message, void* user_data) {
  printf("dart: %s\n", message);
}

int main(int argc, char** argv) {
  if (argc != 7) {
    fprintf(stderr, "usage: host app.so icudtl.dat assets frame.png width height\n");
    return 2;
  }
  output_path = argv[4];

  FlutterEngineAOTDataSource source = {
      .type = kFlutterEngineAOTDataSourceTypeElfPath, .elf_path = argv[1]};
  FlutterEngineAOTData aot = NULL;
  if (FlutterEngineCreateAOTData(&source, &aot) != kSuccess) {
    fprintf(stderr, "could not load %s\n", argv[1]);
    return 1;
  }

  FlutterRendererConfig renderer = {
      .type = kSoftware,
      .software = {.struct_size = sizeof(FlutterSoftwareRendererConfig),
                   .surface_present_callback = Present}};
  FlutterProjectArgs args = {.struct_size = sizeof(FlutterProjectArgs),
                             .icu_data_path = argv[2],
                             .assets_path = argv[3],
                             .aot_data = aot,
                             .log_message_callback = Log};
  FlutterEngine engine = NULL;
  if (FlutterEngineRun(FLUTTER_ENGINE_VERSION, &renderer, &args, NULL,
                       &engine) != kSuccess) {
    fprintf(stderr, "the engine did not start\n");
    return 1;
  }
  FlutterWindowMetricsEvent metrics = {
      .struct_size = sizeof(FlutterWindowMetricsEvent),
      .width = atoi(argv[5]),
      .height = atoi(argv[6]),
      .pixel_ratio = 1};
  FlutterEngineSendWindowMetricsEvent(engine, &metrics);

  // The engine posts its platform tasks to this thread's run loop.
  for (int i = 0; i < 500 && atomic_load(&frames) == 0; i++) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
  }
  int drawn = atomic_load(&frames);
  printf("runs compiled code: %s, frame saved: %s\n",
         FlutterEngineRunsAOTCompiledDartCode() ? "yes" : "no",
         drawn ? "yes" : "no");
  FlutterEngineShutdown(engine);
  FlutterEngineCollectAOTData(aot);
  return drawn ? 0 : 1;
}
