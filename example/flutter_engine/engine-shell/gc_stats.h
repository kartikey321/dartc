// For dartc: each frame's time, the collections in idle time, and with
// gc-timing.patch how long each frame's collections took. With any other dartc,
// and with the VM, it counts frames only.
//
// IDLE_GC=0 leaves out the collections in idle time.
// GC_SLOW_MS sets how long a frame is counted as slow.
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#define GC_FRAMES 8000
typedef struct {
  double work;             // ms of the main thread, without idle work
  double cpu;              // ms of processor time, with it
  int count[2];            // in the frame itself: full, young
  double ms[2];
  double idle;             // ms spent collecting in idle time
} GcFrameStats;
static struct {
  volatile int64_t* words;  // full count and ns, then young count and ns
  int64_t seen[4];          // them at the last frame
  int64_t idle_words[4];    // what of them idle collections added
  uint64_t idle_ns;
  int notices, idle_collections, frames;
  double slack_ms, slow_ms;
  GcFrameStats of[GC_FRAMES];
} gc;

static uint64_t GcNow(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

// Dart_NotifyIdle calls this. The engine gives the time until which nothing
// else waits, in microseconds of the same clock.
__attribute__((visibility("default"), used)) void IdleNotice(int64_t until_us) {
  static int32_t (*collect)(int64_t);
  static int looked, off;
  if (!looked++) {
    const char* idle = getenv("IDLE_GC");
    off = idle && !atoi(idle);
    *(void**)&collect = dlsym(RTLD_DEFAULT, "engineIdleCollect");
  }
  // The engine's clock goes on while the Mac sleeps.
  int64_t left =
      until_us - (int64_t)(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1000);
  gc.slack_ms += left / 1e3;
  gc.notices++;
  int64_t before[4] = {0};
  for (int i = 0; i < 4 && gc.words; i++) before[i] = gc.words[i];
  uint64_t begin = GcNow();
  if (!off && collect) gc.idle_collections += collect(left);
  for (int i = 0; i < 4 && gc.words; i++)
    gc.idle_words[i] += gc.words[i] - before[i];
  gc.idle_ns += GcNow() - begin;
}

// A new frame's work begins.
static void GcOpen(void) {
  static int looked;
  if (!looked++) {
    int64_t (*words)(void);
    *(void**)&words = dlsym(RTLD_DEFAULT, "enginePauseWords");
    if (words) gc.words = (volatile int64_t*)words();
  }
  for (int i = 0; i < 4; i++) {
    gc.seen[i] = gc.words ? gc.words[i] : 0;
    gc.idle_words[i] = 0;
  }
  gc.idle_ns = 0;
}

static void GcFrame(double wall_ms, double cpu_ms) {
  if (gc.frames >= GC_FRAMES) return;
  GcFrameStats* frame = &gc.of[gc.frames++];
  frame->idle = gc.idle_ns / 1e6;
  frame->cpu = cpu_ms;
  frame->work = wall_ms - frame->idle;
  for (int kind = 0; kind < 2; kind++) {
    int64_t n = 0, ns = 0;
    if (gc.words) {
      n = gc.words[kind * 2] - gc.seen[kind * 2] - gc.idle_words[kind * 2];
      ns = gc.words[kind * 2 + 1] - gc.seen[kind * 2 + 1] -
           gc.idle_words[kind * 2 + 1];
    }
    frame->count[kind] = (int)n;
    frame->ms[kind] = ns / 1e6;
  }
}

static void GcLoad(void) {
  const char* slow = getenv("GC_SLOW_MS");
  gc.slow_ms = slow ? atof(slow) : 2;
  gc.frames = gc.notices = gc.idle_collections = 0;
  gc.slack_ms = 0;
}

static int GcAscending(const void* a, const void* b) {
  double x = *(const double*)a, y = *(const double*)b;
  return (x > y) - (x < y);
}

static void GcReport(int load) {
  static double work[GC_FRAMES], pauses[2][GC_FRAMES];
  int counts[2] = {0}, used[2] = {0}, slow = 0, with[2] = {0};
  double idle = 0, inside = 0;
  for (int f = 0; f < gc.frames; f++) {
    GcFrameStats* frame = &gc.of[f];
    work[f] = frame->work;
    idle += frame->idle;
    for (int kind = 0; kind < 2; kind++) {
      counts[kind] += frame->count[kind];
      inside += frame->ms[kind];
      if (frame->count[kind])
        pauses[kind][used[kind]++] = frame->ms[kind] / frame->count[kind];
    }
    if (frame->work < gc.slow_ms) continue;
    slow++;
    for (int kind = 0; kind < 2; kind++) with[kind] += frame->count[kind] > 0;
  }
  if (!gc.frames) return;
  for (int i = 0, last = -1; i < 3; i++) {  // the longest, longest first
    int worst = -1;
    for (int f = 0; f < gc.frames; f++) {
      if (last >= 0 && (gc.of[f].work > gc.of[last].work ||
                        (gc.of[f].work == gc.of[last].work && f <= last)))
        continue;
      if (worst < 0 || gc.of[f].work > gc.of[worst].work) worst = f;
    }
    if (worst < 0) break;
    GcFrameStats* frame = &gc.of[last = worst];
    printf("GC load=%d longest frame=%d work=%.2f cpu=%.2f full=%.2f "
           "young=%.2f\n",
           load, worst, frame->work, frame->cpu - frame->idle,
           frame->ms[0], frame->ms[1]);
  }
  qsort(work, gc.frames, sizeof(double), GcAscending);
  printf("GC load=%d frames=%d work_p50=%.2f work_p99=%.2f work_max=%.2f "
         "slow=%d (of %.1f ms or more) with_full=%d with_young=%d\n",
         load, gc.frames, work[gc.frames / 2], work[(gc.frames - 1) * 99 / 100],
         work[gc.frames - 1], slow, gc.slow_ms, with[0], with[1]);
  const char* names[2] = {"full", "young"};
  for (int kind = 0; kind < 2; kind++) {
    if (!used[kind]) continue;
    qsort(pauses[kind], used[kind], sizeof(double), GcAscending);
    printf("GC load=%d in_frames %s=%d pause_p50=%.3f pause_p90=%.3f "
           "pause_max=%.3f\n",
           load, names[kind], counts[kind], pauses[kind][used[kind] / 2],
           pauses[kind][(used[kind] - 1) * 9 / 10],
           pauses[kind][used[kind] - 1]);
  }
  printf("GC load=%d in_frames_ms=%.1f idle_ms=%.1f idle_collections=%d "
         "idle_notices=%d slack_ms=%.2f\n",
         load, inside, idle, gc.idle_collections, gc.notices,
         gc.notices ? gc.slack_ms / gc.notices : 0);
}
