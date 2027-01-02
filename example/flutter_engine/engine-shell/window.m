// A real window for both engines, drawn with Metal: with the Dart VM, and with
// dartc (DARTC). The engine draws with Impeller, as a Flutter app on macOS does
// unless it says otherwise. Mouse and trackpad events are turned into pointer
// events as the macOS embedder turns them (FlutterViewController.mm). Platform
// and UI are the main thread.
//
//   window <app.so or -> <icudtl.dat> <assets> [--skia] [--shots <folder>]
//          [--measure <load>,...]
//
// With --shots <folder> --click <seconds> it clicks once, waits and saves.
// With --shots it sends its own events through the window, saves what it
// presented after each step, and quits. With --measure it runs each load, which
// is `scroll` (a wheel tick each frame) or `click` (a click, for an app that
// then animates), prints what it took, and quits.
#include <os/signpost.h>
#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>

#include "../engine-frame/save_png.h"
#include "flutter_embedder.h"
#include "measure.h"

static FlutterEngine engine;
static CAMetalLayer* layer;
static id<MTLCommandQueue> queue;
static atomic_bool quit;
static const char* shots;
static double waits;  // --click: seconds to wait after it
static const char* loads;  // of --measure
static bool scrolling;     // the load that ticks a wheel each frame
static atomic_int asked;   // frames the engine was given a vsync for
static double period_ms;   // of the display

static void Check(FlutterEngineResult result, const char* what) {
  if (result == kSuccess) return;
  fprintf(stderr, "%s failed: %d\n", what, result);
  exit(1);
}

// --- The engine's tasks for the platform and UI thread -----------------------

#define MOST_TASKS 1024
static struct {
  FlutterTask task;
  uint64_t at, order;
} tasks[MOST_TASKS];
static int task_count;
static uint64_t task_order;
static pthread_mutex_t task_lock = PTHREAD_MUTEX_INITIALIZER;
static CFRunLoopTimerRef task_timer;
static pthread_t main_thread;

static bool OnMainThread(void* user_data) {
  return pthread_equal(pthread_self(), main_thread);
}

// Sets the timer to the earliest task. The caller holds `task_lock`.
static void Arm(void) {
  uint64_t first = UINT64_MAX;
  for (int i = 0; i < task_count; i++)
    if (tasks[i].at < first) first = tasks[i].at;
  double wait = 1e9;
  if (first != UINT64_MAX) {
    uint64_t now = FlutterEngineGetCurrentTime();
    wait = first > now ? (first - now) / 1e9 : 0;
  }
  CFRunLoopTimerSetNextFireDate(task_timer, CFAbsoluteTimeGetCurrent() + wait);
}

static void PostTask(FlutterTask task, uint64_t at, void* user_data) {
  pthread_mutex_lock(&task_lock);
  if (task_count == MOST_TASKS) abort();
  tasks[task_count].task = task;
  tasks[task_count].at = at;
  tasks[task_count++].order = task_order++;
  Arm();
  pthread_mutex_unlock(&task_lock);
  CFRunLoopWakeUp(CFRunLoopGetMain());
}

// Runs what is due, by time and then by when it was posted.
// HOST_SPIN=ms keeps the thread busy until that long after each frame's task,
// once the task after it, which is the idle notice, has run. The same control
// for both engines: work in idle time can raise the processor's speed.
static bool asked_here;  // the task that runs asked for a vsync
static uint64_t framed_at;

static void KeepBusy(void) {
  static double ms = -1;
  if (ms < 0) {
    const char* spin = getenv("HOST_SPIN");
    ms = spin ? atof(spin) : 0;
  }
  while (WallNow() - framed_at < ms * 1e6) {
  }
  framed_at = 0;
}

static void RunTasks(CFRunLoopTimerRef timer, void* info) {
  uint64_t now = FlutterEngineGetCurrentTime();
  for (;;) {
    pthread_mutex_lock(&task_lock);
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
    } else {
      Arm();
    }
    pthread_mutex_unlock(&task_lock);
    if (next < 0) return;
    uint64_t wall = WallNow(), cpu = CpuNow();
    static os_log_t marks;  // each task as an interval in Apple's tracing tools
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      marks = os_log_create("window", OS_LOG_CATEGORY_POINTS_OF_INTEREST);
    });
    asked_here = false;
    atomic_store(&trace.in_task, true);
    os_signpost_interval_begin(marks, OS_SIGNPOST_ID_EXCLUSIVE, "task");
    FlutterEngineRunTask(engine, &task);
    os_signpost_interval_end(marks, OS_SIGNPOST_ID_EXCLUSIVE, "task");
    atomic_store(&trace.in_task, false);
    uint64_t took = WallNow() - wall;
    record.busy_wall += took;
    record.busy_cpu += CpuNow() - cpu;
    if (asked_here) {
      record.frame_wall += took;
      framed_at = WallNow();
    } else if (framed_at) {
      KeepBusy();
    }
  }
}

// --- Drawing -----------------------------------------------------------------

// The drawables the engine is drawing into, until it presents them. Skia
// releases a texture itself and Impeller does not, so they are kept here.
static NSMutableDictionary<NSNumber*, id<CAMetalDrawable>>* drawables;
static int64_t drawable_id;
static atomic_int presented;
// The last presented frame, kept only with --shots.
static NSMutableData* last_frame;
static size_t last_width, last_height;

static FlutterMetalTexture NextDrawable(void* user_data,
                                        const FlutterFrameInfo* info) {
  FlutterMetalTexture texture = {.struct_size = sizeof(FlutterMetalTexture)};
  @autoreleasepool {
    CGSize size = CGSizeMake(info->size.width, info->size.height);
    if (!CGSizeEqualToSize(layer.drawableSize, size)) layer.drawableSize = size;
    id<CAMetalDrawable> drawable = [layer nextDrawable];
    if (!drawable) return texture;
    @synchronized(drawables) {
      drawables[@(++drawable_id)] = drawable;
      texture.texture_id = drawable_id;
    }
    texture.texture = (__bridge FlutterMetalTextureHandle)drawable.texture;
  }
  return texture;
}

// Adds a copy of the texture to the commands, to read once they have run.
static id<MTLBuffer> Copy(id<MTLCommandBuffer> commands,
                          id<MTLTexture> texture) {
  size_t row = texture.width * 4;
  id<MTLBuffer> buffer =
      [queue.device newBufferWithLength:row * texture.height
                                options:MTLResourceStorageModeShared];
  id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
  [blit copyFromTexture:texture
                   sourceSlice:0
                   sourceLevel:0
                  sourceOrigin:MTLOriginMake(0, 0, 0)
                    sourceSize:MTLSizeMake(texture.width, texture.height, 1)
                      toBuffer:buffer
             destinationOffset:0
        destinationBytesPerRow:row
      destinationBytesPerImage:row * texture.height];
  [blit endEncoding];
  return buffer;
}

static bool Present(void* user_data, const FlutterMetalTexture* texture) {
  @autoreleasepool {
    id<CAMetalDrawable> drawable;
    @synchronized(drawables) {
      drawable = drawables[@(texture->texture_id)];
      // Drop this one, and any older one that a failed frame left.
      for (NSNumber* key in drawables.allKeys)
        if (key.longLongValue <= texture->texture_id)
          [drawables removeObjectForKey:key];
    }
    if (!drawable) return false;
    id<MTLCommandBuffer> commands = [queue commandBuffer];
    id<MTLBuffer> copy = shots ? Copy(commands, drawable.texture) : nil;
    [commands presentDrawable:drawable];
    [commands commit];
    if (copy) {
      [commands waitUntilCompleted];
      @synchronized(last_frame) {
        [last_frame setData:[NSData dataWithBytes:copy.contents
                                           length:copy.length]];
        last_width = drawable.texture.width;
        last_height = drawable.texture.height;
      }
    }
    if (loads) {
      static uint64_t last;
      uint64_t now = WallNow();
      if (atomic_load(&recording) && (now - last) / 1e6 > 1.5 * period_ms)
        atomic_fetch_add(&late, 1);
      last = now;
      if (!atomic_load(&presented))
        printf("RESULT startup_ms=%.1f\n", SinceStartMs());
    }
    atomic_fetch_add(&presented, 1);
  }
  return true;
}

// --- Messages between the engine and the app ---------------------------------

static void Received(const FlutterPlatformMessage* message, void* user_data) {
  static NSMutableSet<NSString*>* seen;
  if (!seen) seen = [NSMutableSet set];
  NSString* channel = @(message->channel);
  if (![seen containsObject:channel]) {
    [seen addObject:channel];
    printf("the app sent a message on %s\n", message->channel);
  }
  if (message->response_handle)
    FlutterEngineSendPlatformMessageResponse(engine, message->response_handle,
                                             NULL, 0);
}

static void SendLifecycle(const char* state) {
  FlutterPlatformMessage message = {
      .struct_size = sizeof(FlutterPlatformMessage),
      .channel = "flutter/lifecycle",
      .message = (const uint8_t*)state,
      .message_size = strlen(state)};
  FlutterEngineSendPlatformMessage(engine, &message);
}

// --- The view: its size, frames and input ------------------------------------

@interface View : NSView <NSWindowDelegate>
- (void)pointer:(NSEvent*)event at:(NSPoint)point phase:(FlutterPointerPhase)p;
- (void)scroll:(NSEvent*)event at:(NSPoint)point;
- (void)sendSize;
@end

@implementation View {
  bool _added, _down, _gesture;
  int64_t _buttons;
  double _panX, _panY;
  atomic_intptr_t _baton;
  CADisplayLink* _link;
}

- (BOOL)isFlipped {
  return YES;
}
- (BOOL)acceptsFirstResponder {
  return YES;
}
- (BOOL)acceptsFirstMouse:(NSEvent*)event {
  return YES;
}

- (void)updateTrackingAreas {
  [super updateTrackingAreas];
  for (NSTrackingArea* area in self.trackingAreas) [self removeTrackingArea:area];
  [self addTrackingArea:[[NSTrackingArea alloc]
                            initWithRect:NSZeroRect
                                 options:NSTrackingMouseEnteredAndExited |
                                         NSTrackingMouseMoved |
                                         NSTrackingActiveInKeyWindow |
                                         NSTrackingInVisibleRect
                                   owner:self
                                userInfo:nil]];
}

- (void)sendSize {
  if (!engine) return;
  CGFloat scale = self.window.backingScaleFactor;
  layer.contentsScale = scale;
  FlutterWindowMetricsEvent metrics = {
      .struct_size = sizeof(FlutterWindowMetricsEvent),
      .width = (size_t)(self.bounds.size.width * scale),
      .height = (size_t)(self.bounds.size.height * scale),
      .pixel_ratio = scale};
  FlutterEngineSendWindowMetricsEvent(engine, &metrics);
}
- (void)setFrameSize:(NSSize)size {
  [super setFrameSize:size];
  [self sendSize];
}
- (void)viewDidChangeBackingProperties {
  [super viewDidChangeBackingProperties];
  [self sendSize];
}

// The display link ticks only while the engine waits for a frame.
- (void)startLink {
  _link = [self displayLinkWithTarget:self selector:@selector(tick:)];
  [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)stopLink {
  [_link invalidate];
}
- (void)wait:(intptr_t)baton {
  atomic_store(&_baton, baton);
  _link.paused = NO;
}
- (void)tick:(CADisplayLink*)link {
  // The scroll load ticks the wheel at every tick of the display, so that it
  // does not stop when a tick lands in the frame that is being built.
  if (scrolling) [self wheel];
  intptr_t waiting = atomic_exchange(&_baton, 0);
  if (!waiting) {
    link.paused = !scrolling;
    return;
  }
  period_ms = link.duration * 1e3;
  NextFrame();
  uint64_t now = FlutterEngineGetCurrentTime();
  FlutterEngineOnVsync(engine, waiting, now,
                       now + (uint64_t)(link.duration * 1e9));
  atomic_fetch_add(&asked, 1);
}

// The scroll load: 6 points a frame, turning round every 120 frames.
- (void)wheel {
  CGFloat scale = layer.contentsScale;
  static bool added;
  FlutterPointerEvent sent = {
      .struct_size = sizeof(FlutterPointerEvent),
      .phase = added ? kHover : kAdd,
      .timestamp = FlutterEngineGetCurrentTime() / 1000,
      .x = 200 * scale,
      .y = 400 * scale,
      .device_kind = kFlutterPointerDeviceKindMouse};
  if (added) {
    sent.signal_kind = kFlutterPointerSignalKindScroll;
    sent.scroll_delta_y = (atomic_load(&asked) / 120 % 2 ? -6 : 6) * scale;
  }
  FlutterEngineSendPointerEvent(engine, &sent, 1);
  added = true;
}

- (void)pointer:(NSEvent*)event
             at:(NSPoint)point
          phase:(FlutterPointerPhase)phase {
  if (_added && phase == kAdd) return;
  if (!_added && phase == kRemove) return;
  if (!_added && phase != kAdd) [self pointer:event at:point phase:kAdd];
  CGFloat scale = layer.contentsScale;
  bool gesture = phase == kPanZoomStart || phase == kPanZoomUpdate ||
                 phase == kPanZoomEnd;
  FlutterPointerEvent sent = {
      .struct_size = sizeof(FlutterPointerEvent),
      .phase = phase,
      .timestamp = (size_t)(event.timestamp * 1e6),
      .x = point.x * scale,
      .y = point.y * scale,
      .device = gesture ? 1 : 0,
      .device_kind = gesture ? kFlutterPointerDeviceKindTrackpad
                             : kFlutterPointerDeviceKindMouse,
      .buttons = phase == kAdd || gesture ? 0 : _buttons};
  if (phase == kPanZoomUpdate) {
    _panX += event.scrollingDeltaX * scale;
    _panY += event.scrollingDeltaY * scale;
    sent.pan_x = _panX;
    sent.pan_y = _panY;
    sent.scale = 1;
  } else if (phase != kPanZoomStart && phase != kPanZoomEnd &&
             event.type == NSEventTypeScrollWheel) {
    // A wheel without precise deltas counts lines, of 40 points each.
    double line = event.hasPreciseScrollingDeltas ? 1 : 40;
    sent.signal_kind = kFlutterPointerSignalKindScroll;
    sent.scroll_delta_x = -event.scrollingDeltaX * line * scale;
    sent.scroll_delta_y = -event.scrollingDeltaY * line * scale;
  }
  FlutterEngineSendPointerEvent(engine, &sent, 1);
  if (phase == kAdd) _added = true;
  if (phase == kRemove) _added = false;
  if (phase == kDown) _down = true;
  if (phase == kUp) _down = false;
}

- (void)scroll:(NSEvent*)event at:(NSPoint)point {
  NSEventPhase phase = event.phase;
  if (phase == NSEventPhaseBegan || phase == NSEventPhaseMayBegin) {
    if (_gesture) return;
    _gesture = true;
    _panX = _panY = 0;
    [self pointer:event at:point phase:kPanZoomStart];
  } else if (phase == NSEventPhaseChanged) {
    if (_gesture) [self pointer:event at:point phase:kPanZoomUpdate];
  } else if (phase == NSEventPhaseEnded || phase == NSEventPhaseCancelled) {
    if (_gesture) [self pointer:event at:point phase:kPanZoomEnd];
    _gesture = false;
  } else if (event.momentumPhase == NSEventPhaseNone) {
    [self pointer:event at:point phase:_down ? kMove : kHover];
  }  // Momentum is skipped: Flutter makes its own.
}

- (NSPoint)pointOf:(NSEvent*)event {
  return [self convertPoint:event.locationInWindow fromView:nil];
}
- (void)button:(NSEvent*)event down:(bool)down mask:(int64_t)mask {
  _buttons = down ? _buttons | mask : _buttons & ~mask;
  FlutterPointerPhase phase = _buttons == 0 ? (_down ? kUp : kHover)
                                            : (_down ? kMove : kDown);
  [self pointer:event at:[self pointOf:event] phase:phase];
}
- (void)mouseDown:(NSEvent*)event {
  [self button:event down:true mask:kFlutterPointerButtonMousePrimary];
}
- (void)mouseDragged:(NSEvent*)event {
  [self button:event down:true mask:kFlutterPointerButtonMousePrimary];
}
- (void)mouseUp:(NSEvent*)event {
  [self button:event down:false mask:kFlutterPointerButtonMousePrimary];
}
- (void)rightMouseDown:(NSEvent*)event {
  [self button:event down:true mask:kFlutterPointerButtonMouseSecondary];
}
- (void)rightMouseDragged:(NSEvent*)event {
  [self button:event down:true mask:kFlutterPointerButtonMouseSecondary];
}
- (void)rightMouseUp:(NSEvent*)event {
  [self button:event down:false mask:kFlutterPointerButtonMouseSecondary];
}
- (void)mouseMoved:(NSEvent*)event {
  [self pointer:event at:[self pointOf:event] phase:kHover];
}
- (void)mouseEntered:(NSEvent*)event {
  [self pointer:event at:[self pointOf:event] phase:kAdd];
}
- (void)mouseExited:(NSEvent*)event {
  if (!_down) [self pointer:event at:[self pointOf:event] phase:kRemove];
}
- (void)scrollWheel:(NSEvent*)event {
  [self scroll:event at:[self pointOf:event]];
}

- (void)windowWillClose:(NSNotification*)notification {
  atomic_store(&quit, true);
}
- (void)windowDidBecomeKey:(NSNotification*)notification {
  if (engine) SendLifecycle("AppLifecycleState.resumed");
}
- (void)windowDidResignKey:(NSNotification*)notification {
  if (engine) SendLifecycle("AppLifecycleState.inactive");
}
- (void)quit:(id)sender {
  atomic_store(&quit, true);
}
@end

static View* view;

static void OnVsync(void* user_data, intptr_t baton) {
  asked_here = true;
  [view wait:baton];
}

// Handles events and runs the run loop, which holds the engine's tasks and the
// display link.
static void Pump(double seconds) {
  NSDate* end = [NSDate dateWithTimeIntervalSinceNow:seconds];
  do {
    @autoreleasepool {
      // Waiting here runs the run loop.
      NSEvent* event = [NSApp nextEventMatchingMask:NSEventMaskAny
                                          untilDate:end
                                             inMode:NSDefaultRunLoopMode
                                            dequeue:YES];
      if (event) [NSApp sendEvent:event];
    }
  } while (!atomic_load(&quit) && end.timeIntervalSinceNow > 0);
}

// --- The scripted run --------------------------------------------------------

// Waits until nothing has been presented for 0.7 s.
static void Settle(void) {
  int last = -1;
  while (last != atomic_load(&presented) && !atomic_load(&quit)) {
    last = atomic_load(&presented);
    Pump(0.7);
  }
}

// Saves the last presented frame.
static void Write(const char* name) {
  char path[1024];
  snprintf(path, sizeof(path), "%s/%s.png", shots, name);
  @synchronized(last_frame) {
    NSMutableData* rgba = [last_frame mutableCopy];
    uint8_t* at = rgba.mutableBytes;
    for (size_t i = 0; i < rgba.length; i += 4) {
      uint8_t blue = at[i];
      at[i] = at[i + 2];
      at[i + 2] = blue;
    }
    if (!rgba.length || !SavePng(path, at, last_width * 4, last_height)) {
      fprintf(stderr, "no frame to save for %s\n", name);
      exit(1);
    }
  }
  printf("%s: %zux%zu, %d frames so far\n", name, last_width, last_height,
         atomic_load(&presented));
}

static void Save(const char* name) {
  Settle();
  Write(name);
}

// A mouse event at a point of the view, through the window as a real one goes.
static void Mouse(NSEventType type, double x, double y) {
  NSPoint point = [view convertPoint:NSMakePoint(x, y) toView:nil];
  NSEvent* event =
      [NSEvent mouseEventWithType:type
                         location:point
                    modifierFlags:0
                        timestamp:NSProcessInfo.processInfo.systemUptime
                     windowNumber:view.window.windowNumber
                          context:nil
                      eventNumber:0
                       clickCount:1
                         pressure:1];
  [view.window sendEvent:event];
  Pump(0.05);
}

// A wheel tick (no phase) or a step of a trackpad gesture.
static void Scroll(double x, double y, int delta, int phase) {
  CGEventRef raw = CGEventCreateScrollWheelEvent(
      NULL, phase ? kCGScrollEventUnitPixel : kCGScrollEventUnitLine, 1, delta);
  if (phase) {
    CGEventSetIntegerValueField(raw, kCGScrollWheelEventIsContinuous, 1);
    CGEventSetIntegerValueField(raw, kCGScrollWheelEventScrollPhase, phase);
  }
  [view scroll:[NSEvent eventWithCGEvent:raw] at:NSMakePoint(x, y)];
  CFRelease(raw);
  Pump(0.02);
}

static void Script(void) {
  Save("1-start");
  Mouse(NSEventTypeMouseMoved, 200, 116);
  Mouse(NSEventTypeLeftMouseDown, 200, 116);
  Mouse(NSEventTypeLeftMouseUp, 200, 116);
  Save("2-clicked");
  for (int i = 0; i < 3; i++) Scroll(200, 400, -1, 0);
  Save("3-wheel");
  Scroll(200, 400, 0, kCGScrollPhaseBegan);
  for (int i = 0; i < 10; i++) Scroll(200, 400, -20, kCGScrollPhaseChanged);
  Pump(0.2);  // a pause, so that the list is not flung
  Scroll(200, 400, 0, kCGScrollPhaseEnded);
  Save("4-trackpad");
  [view.window setContentSize:NSMakeSize(500, 500)];
  Save("5-resized");
}

// --- The measured run ---------------------------------------------------------

// Pumps until the engine has been given `frames` more vsyncs.
static void Frames(int frames) {
  int until = atomic_load(&asked) + frames;
  double deadline = CACurrentMediaTime() + 30 + frames / 10.0;
  while (atomic_load(&asked) < until && !atomic_load(&quit)) {
    Pump(0.05);
    if (CACurrentMediaTime() > deadline) {
      fprintf(stderr, "frames stopped coming: is the window hidden?\n");
      exit(1);
    }
  }
}

static NSEvent* MouseEvent(NSEventType type, double x, double y) {
  return
      [NSEvent mouseEventWithType:type
                         location:[view convertPoint:NSMakePoint(x, y)
                                              toView:nil]
                    modifierFlags:0
                        timestamp:NSProcessInfo.processInfo.systemUptime
                     windowNumber:view.window.windowNumber
                          context:nil
                      eventNumber:0
                       clickCount:1
                         pressure:1];
}

// Clicks once, then sends nothing for so long, and saves what is on screen.
static void ClickAndWait(double seconds) {
  Save("1-start");
  Mouse(NSEventTypeMouseMoved, 200, 116);
  Mouse(NSEventTypeLeftMouseDown, 200, 116);
  Mouse(NSEventTypeLeftMouseUp, 200, 116);
  Pump(seconds);
  Write("2-waited");
}

static void Measure(void) {
  Pump(2);
  printf("RESULT rest_mb=%.1f\n", FootprintMb(NULL));
  int number = 0;
  TraceStart();
  for (const char* load = loads; load; load = strchr(load, ',')) {
    if (*load == ',') load++;
    scrolling = !strncmp(load, "scroll", 6);
    if (scrolling) {
      [view wheel];  // the first tick asks for the first frame
      [view wheel];
    } else {
      [view mouseDown:MouseEvent(NSEventTypeLeftMouseDown, 200, 300)];
      [view mouseUp:MouseEvent(NSEventTypeLeftMouseUp, 200, 300)];
    }
    Frames(120);  // to warm up
    record.count = 0;
    record.open = false;
    atomic_store(&late, 0);
    TraceLoad(number + 1);
    GcLoad();
    double cpu = ProcessCpuMs(), began = CACurrentMediaTime();
    atomic_store(&recording, true);
    const char* wanted = getenv("MEASURE_FRAMES");
    Frames(wanted ? atoi(wanted) + 1 : 601);
    atomic_store(&recording, false);
    cpu = ProcessCpuMs() - cpu;
    double seconds = CACurrentMediaTime() - began;
    int count = record.count;
    qsort(record.wall, count, sizeof(double), Ascending);
    qsort(record.cpu, count, sizeof(double), Ascending);
    printf("RESULT load=%d frames=%d period_ms=%.2f seconds=%.2f "
           "ui_p50=%.3f ui_p90=%.3f ui_p99=%.3f ui_max=%.3f "
           "ui_cpu_p50=%.3f process_cpu_ms=%.3f late=%d mb=%.1f\n",
           ++number, count, period_ms, seconds, At(record.wall, count, 0.5),
           At(record.wall, count, 0.9), At(record.wall, count, 0.99),
           record.wall[count - 1], At(record.cpu, count, 0.5), cpu / count,
           atomic_load(&late), FootprintMb(NULL));
    int unframed = 0;
    for (int f = 0; f < count; f++) unframed += record.frame[f] == 0;
    qsort(record.frame, count, sizeof(double), Ascending);
    qsort(record.other, count, sizeof(double), Ascending);
    printf("TASK load=%d frame_p50=%.3f frame_p90=%.3f frame_p99=%.3f "
           "frame_max=%.3f other_p50=%.3f other_p99=%.3f unframed=%d\n",
           number, At(record.frame, count, 0.5), At(record.frame, count, 0.9),
           At(record.frame, count, 0.99), record.frame[count - 1],
           At(record.other, count, 0.5), At(record.other, count, 0.99),
           unframed);
    TraceReport();
    GcReport(number);
    if (shots) {  // to see what the load draws; the copies skew its numbers
      char name[32];
      snprintf(name, sizeof(name), "load-%d", number);
      Write(name);
    }
    scrolling = false;
  }
  double peak = 0;
  FootprintMb(&peak);
  printf("RESULT peak_mb=%.1f\n", peak);
}

// --- Start and end -----------------------------------------------------------

static NSWindow* OpenWindow(NSString* title) {
  [NSApplication sharedApplication];
  NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
  view = [[View alloc] initWithFrame:NSMakeRect(0, 0, 400, 600)];
  layer = [CAMetalLayer layer];
  layer.device = queue.device;
  layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
  layer.framebufferOnly = shots == NULL;
  layer.contentsGravity = kCAGravityTopLeft;
  view.layer = layer;
  view.wantsLayer = YES;
  NSWindow* window = [[NSWindow alloc]
      initWithContentRect:view.frame
                styleMask:NSWindowStyleMaskTitled |
                          NSWindowStyleMaskClosable |
                          NSWindowStyleMaskResizable |
                          NSWindowStyleMaskMiniaturizable
                  backing:NSBackingStoreBuffered
                    defer:NO];
  window.releasedWhenClosed = NO;
  window.title = title;
  window.contentView = view;
  window.delegate = view;
  NSMenu* menu = [NSMenu new];
  NSMenuItem* item = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];
  item.submenu = [NSMenu new];
  [item.submenu addItemWithTitle:@"Quit" action:@selector(quit:)
                   keyEquivalent:@"q"]
      .target = view;
  NSApp.mainMenu = menu;
  [window center];
  [NSApp finishLaunching];
  if (loads) {
    window.level = NSFloatingWindowLevel;
    window.ignoresMouseEvents = YES;
    [window orderFrontRegardless];
  } else if (shots) {
    // A scripted run sends its own events, so it leaves the keyboard with
    // whoever has it. Other windows can be brought over this one.
    [window orderFrontRegardless];
    [window makeFirstResponder:view];
  } else {
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:view];
    [NSApp activate];
  }
  return window;
}

int main(int argc, char** argv) {
  if (argc < 4) {
    fprintf(stderr, "usage: window app.so icudtl assets [--skia] [--shots dir]\n");
    return 2;
  }
  setvbuf(stdout, NULL, _IONBF, 0);
  // Time for a tracer to attach. Recording a program that the tracer itself
  // started leaves the main thread's states out.
  const char* wait = getenv("START_WAIT");
  if (wait) sleep(atoi(wait));
  const char* impeller = "--enable-impeller=true";
  for (int i = 4; i < argc; i++) {
    if (!strcmp(argv[i], "--skia")) impeller = "--enable-impeller=false";
    if (!strcmp(argv[i], "--shots") && i + 1 < argc) shots = argv[++i];
    if (!strcmp(argv[i], "--click") && i + 1 < argc) waits = atof(argv[++i]);
    if (!strcmp(argv[i], "--measure") && i + 1 < argc) loads = argv[++i];
  }
  FlutterEngineAOTData aot = NULL;
#ifndef DARTC  // with dartc the app is in the program
  FlutterEngineAOTDataSource source = {
      .type = kFlutterEngineAOTDataSourceTypeElfPath, .elf_path = argv[1]};
  Check(FlutterEngineCreateAOTData(&source, &aot), "loading the app");
  NSString* title = @"Flutter on the Dart VM";
#else
  NSString* title = @"Flutter on dartc";
#endif
  id<MTLDevice> device = MTLCreateSystemDefaultDevice();
  queue = [device newCommandQueue];
  drawables = [NSMutableDictionary dictionary];
  last_frame = [NSMutableData data];
  NSWindow* window = OpenWindow(title);

  main_thread = pthread_self();
  task_timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 1e9,
                                    1e9, 0, 0, RunTasks, NULL);
  CFRunLoopAddTimer(CFRunLoopGetMain(), task_timer, kCFRunLoopCommonModes);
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
      .type = kMetal,
      .metal = {.struct_size = sizeof(FlutterMetalRendererConfig),
                .device = (__bridge void*)device,
                .present_command_queue = (__bridge void*)queue,
                .get_next_drawable_callback = NextDrawable,
                .present_drawable_callback = Present}};
  const char* switches[] = {argv[0], impeller};
  FlutterProjectArgs args = {.struct_size = sizeof(FlutterProjectArgs),
                             .icu_data_path = argv[2],
                             .assets_path = argv[3],
                             .aot_data = aot,
                             .command_line_argc = 2,
                             .command_line_argv = switches,
                             .custom_task_runners = &runners,
                             .vsync_callback = OnVsync,
                             .platform_message_callback = Received};
  Check(FlutterEngineRun(FLUTTER_ENGINE_VERSION, &renderer, &args, NULL,
                         &engine),
        "starting the engine");
  [view startLink];
  [view sendSize];
  SendLifecycle("AppLifecycleState.resumed");
  printf("window %ld\n", (long)window.windowNumber);

  if (loads) {
    Measure();
  } else if (shots && waits > 0) {
    ClickAndWait(waits);
  } else if (shots) {
    Script();
  } else {
    while (!atomic_load(&quit)) Pump(0.25);
  }
  [view stopLink];
  Check(FlutterEngineShutdown(engine), "shutting down");
  printf("shut down\n");
  return 0;
}
