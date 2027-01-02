// Parts of this file are from the Flutter engine, under the BSD license in
// ../../LICENSE.flutter.
// Copyright 2013 The Flutter Authors. All rights reserved.

// What tonic does with the VM's queues, on dartc's.
#include <CoreFoundation/CoreFoundation.h>

#include "flutter/lib/ui/ui_dart_state.h"
#include "third_party/tonic/dart_message_handler.h"
#include "third_party/tonic/dart_microtask_queue.h"
#include "third_party/tonic/file_loader/file_loader.h"

// The exports of shell.dart.
extern "C" void engineMicrotasks();
extern "C" int64_t engineNextTimer(int64_t* left);
extern "C" void engineTimers();
extern "C" int32_t engineEventQueue();
extern "C" int32_t engineHasNewWaits();

namespace tonic {

// dartc has no messages to hand out to a VM's handler, and loads no files.
DartMessageHandler::DartMessageHandler()
    : handled_first_message_(false),
      isolate_exited_(false),
      isolate_had_uncaught_exception_error_(false),
      isolate_had_fatal_error_(false),
      isolate_last_error_(kNoError) {}
DartMessageHandler::~DartMessageHandler() = default;

FileLoader::FileLoader(int dirfd) : dirfd_(dirfd) {}
FileLoader::~FileLoader() = default;

// When the timer is due that a task is posted for, by dartc's clock.
static int64_t armed = INT64_MAX;

// dartc waits for sockets and the like with a kqueue. It tells the kqueue what
// it waits for only when it looks at it, and hears of what has come in only
// then. The run loop of this thread watches the kqueue, and each look is a task
// of its own, so that no callback runs between the two halves of a frame.
static fml::RefPtr<fml::TaskRunner>* ui_runner;
static CFFileDescriptorRef watched;
static bool looking;

static void Look() {
  if (looking) return;
  looking = true;
  (*ui_runner)->PostTask([] {
    looking = false;
    engineTimers();
    CFFileDescriptorEnableCallBacks(watched, kCFFileDescriptorReadCallBack);
  });
}

static void Watch() {
  ui_runner = new fml::RefPtr<fml::TaskRunner>(
      flutter::UIDartState::Current()->GetTaskRunners().GetUITaskRunner());
  watched = CFFileDescriptorCreate(
      nullptr, engineEventQueue(), false,
      [](CFFileDescriptorRef, CFOptionFlags, void*) { Look(); }, nullptr);
  CFRunLoopSourceRef source =
      CFFileDescriptorCreateRunLoopSource(nullptr, watched, 0);
  CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
  CFRelease(source);
  CFFileDescriptorEnableCallBacks(watched, kCFFileDescriptorReadCallBack);
}

// The engine drains microtasks after each task it runs on the UI thread, and
// between the two halves of a frame. dartc keeps the queue itself; a timer
// needs a task of its own, which this posts. A task that an earlier timer
// overtook still runs, and leaves `armed` to the one that replaced it.
static void Drain() {
  engineMicrotasks();
  if (!watched) Watch();
  if (engineHasNewWaits()) Look();
  int64_t left = 0;
  int64_t due = engineNextTimer(&left);
  if (due < 0 || due >= armed) return;
  armed = due;
  flutter::UIDartState::Current()->GetTaskRunners().GetUITaskRunner()
      ->PostDelayedTask(
          [due] {
            if (armed == due) armed = INT64_MAX;
            engineTimers();
          },
          fml::TimeDelta::FromNanoseconds(left));
}

DartMicrotaskQueue::DartMicrotaskQueue() : last_error_(kNoError) {}
DartMicrotaskQueue::~DartMicrotaskQueue() = default;
void DartMicrotaskQueue::ScheduleMicrotask(Dart_Handle) {}
void DartMicrotaskQueue::RunMicrotasks() {
  Drain();
}
DartErrorHandleType DartMicrotaskQueue::GetLastError() {
  return last_error_;
}

}  // namespace tonic
