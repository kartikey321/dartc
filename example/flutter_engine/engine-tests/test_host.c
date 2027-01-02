// A host without a window, for the engine's own dart:ui tests, for both
// engines: with the Dart VM, and with dartc (DARTC). It draws into memory,
// answers every platform message with nothing and runs until it is stopped.
//
//   test_host <app.so or -> <icudtl.dat> <assets> <seconds>
#include <CoreFoundation/CoreFoundation.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "flutter_embedder.h"

static FlutterEngine engine;
static atomic_intptr_t baton;
static pthread_t main_thread;

static void OnVsync(void* user_data, intptr_t new_baton) {
  atomic_store(&baton, new_baton);
}

static bool Present(void* user_data, const void* pixels, size_t row_bytes,
                    size_t height) {
  return true;
}

static void Log(const char* tag, const char* message, void* user_data) {
  printf("%s\n", message);
}

static void Received(const FlutterPlatformMessage* message, void* user_data) {
  if (message->response_handle) {
    FlutterEngineSendPlatformMessageResponse(engine, message->response_handle,
                                             NULL, 0);
  }
}

// --- The engine's tasks for the platform and UI thread -----------------------

#define MOST_TASKS 4096
static struct {
  FlutterTask task;
  uint64_t at, order;
} tasks[MOST_TASKS];
static int task_count;
static uint64_t task_order;
static pthread_mutex_t task_lock = PTHREAD_MUTEX_INITIALIZER;

static bool OnMainThread(void* user_data) {
  return pthread_equal(pthread_self(), main_thread);
}

static void PostTask(FlutterTask task, uint64_t at, void* user_data) {
  pthread_mutex_lock(&task_lock);
  if (task_count == MOST_TASKS) abort();
  tasks[task_count].task = task;
  tasks[task_count].at = at;
  tasks[task_count++].order = task_order++;
  pthread_mutex_unlock(&task_lock);
  CFRunLoopWakeUp(CFRunLoopGetMain());
}

// Runs one task that is due, by time and then by when it was posted.
static bool RunTask(void) {
  pthread_mutex_lock(&task_lock);
  uint64_t now = FlutterEngineGetCurrentTime();
  int next = -1;
  for (int i = 0; i < task_count; i++) {
    if (tasks[i].at > now) continue;
    if (next < 0 || tasks[i].at < tasks[next].at ||
        (tasks[i].at == tasks[next].at && tasks[i].order < tasks[next].order))
      next = i;
  }
  FlutterTask task;
  if (next >= 0) {
    task = tasks[next].task;
    tasks[next] = tasks[--task_count];
  }
  pthread_mutex_unlock(&task_lock);
  if (next >= 0) FlutterEngineRunTask(engine, &task);
  return next >= 0;
}

int main(int argc, char** argv) {
  if (argc != 5) {
    fprintf(stderr, "usage: test_host app.so icudtl.dat assets seconds\n");
    return 2;
  }
  setvbuf(stdout, NULL, _IONBF, 0);
  FlutterEngineAOTData aot = NULL;
#ifndef DARTC  // with dartc the app is in the program
  FlutterEngineAOTDataSource source = {
      .type = kFlutterEngineAOTDataSourceTypeElfPath, .elf_path = argv[1]};
  if (FlutterEngineCreateAOTData(&source, &aot) != kSuccess) return 1;
#endif
  main_thread = pthread_self();
  FlutterTaskRunnerDescription runner = {
      .struct_size = sizeof(FlutterTaskRunnerDescription),
      .runs_task_on_current_thread_callback = OnMainThread,
      .post_task_callback = PostTask,
      .identifier = 1};
  FlutterCustomTaskRunners runners = {
      .struct_size = sizeof(FlutterCustomTaskRunners),
      .platform_task_runner = &runner,
      .ui_task_runner = &runner};
  FlutterRendererConfig renderer = {
      .type = kSoftware,
      .software = {.struct_size = sizeof(FlutterSoftwareRendererConfig),
                   .surface_present_callback = Present}};
  // As testing/run_tests.py gives them to flutter_tester.
  const char* switches[] = {argv[0], "--use-test-fonts",
                            "--disable-asset-fonts"};
  FlutterProjectArgs args = {.struct_size = sizeof(FlutterProjectArgs),
                             .command_line_argc = 3,
                             .command_line_argv = switches,
                             .icu_data_path = argv[2],
                             .assets_path = argv[3],
                             .aot_data = aot,
                             .custom_task_runners = &runners,
                             .vsync_callback = OnVsync,
                             .platform_message_callback = Received,
                             .log_message_callback = Log};
  if (FlutterEngineRun(FLUTTER_ENGINE_VERSION, &renderer, &args, NULL,
                       &engine) != kSuccess) {
    return 1;
  }
  // The size that flutter_tester gives its one view.
  FlutterWindowMetricsEvent metrics = {
      .struct_size = sizeof(FlutterWindowMetricsEvent),
      .width = 2400,
      .height = 1800,
      .pixel_ratio = 3};
  FlutterEngineSendWindowMetricsEvent(engine, &metrics);

  double end = FlutterEngineGetCurrentTime() / 1e9 + atof(argv[4]);
  while (FlutterEngineGetCurrentTime() / 1e9 < end) {
    intptr_t waiting = atomic_exchange(&baton, 0);
    if (waiting) {
      uint64_t now = FlutterEngineGetCurrentTime();
      FlutterEngineOnVsync(engine, waiting, now, now + 16667000);
    }
    // The run loop also has what dartc's host watches for sockets.
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, RunTask() ? 0 : 0.0005, true);
  }
  printf("test_host: time is up\n");
  fflush(stdout);
  _Exit(3);
}
