// With FRAME_TRACE set, window.m --measure says what each slow frame was doing.
// A thread reads the main thread's stack every 0.2 ms; each frame keeps its wall
// and CPU time and how often dartc's collector ran. The value of FRAME_TRACE is
// the time in ms from which on a frame is slow.
#include <dlfcn.h>
#include <mach/mach.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define DEPTH 24
#define SAMPLES 200000
#define TRACED 8000

typedef struct {
  uint64_t at;  // ns
  int depth;
  int state;  // of the thread before it was stopped: TH_STATE_*
  uintptr_t pc[DEPTH];
} Sample;

static struct {
  Sample* samples;
  atomic_int count;
  mach_port_t main_thread;
  double slow_ms;
  int64_t (*collections)(void);  // of the dartc app library, else NULL
  struct {
    uint64_t begin, end;
    double wall, cpu;
    int64_t collections;
  } frames[TRACED];
  int frame_count;
  uint64_t began;  // of the frame that is open
  int64_t collected;
  int load;
  atomic_bool in_task;  // the main thread is running one of the engine's
} trace;

static uint64_t TraceNow(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

// Nothing here may lock or allocate: the other thread is stopped.
static void TakeSample(void) {
  int at = atomic_load(&trace.count);
  if (at >= SAMPLES || !atomic_load(&trace.in_task)) return;
  Sample* s = &trace.samples[at];
  thread_basic_info_data_t basic;
  mach_msg_type_number_t size = THREAD_BASIC_INFO_COUNT;
  s->state = thread_info(trace.main_thread, THREAD_BASIC_INFO,
                         (thread_info_t)&basic, &size)
                 ? 0
                 : basic.run_state;
  if (thread_suspend(trace.main_thread)) return;
  arm_thread_state64_t state;
  mach_msg_type_number_t count = ARM_THREAD_STATE64_COUNT;
  s->depth = 0;
  if (!thread_get_state(trace.main_thread, ARM_THREAD_STATE64,
                        (thread_state_t)&state, &count)) {
    s->at = TraceNow();
    s->pc[s->depth++] = arm_thread_state64_get_pc(state);
    uintptr_t fp = arm_thread_state64_get_fp(state);
    while (fp && s->depth < DEPTH) {
      uintptr_t pair[2];
      vm_size_t read = 0;
      if (vm_read_overwrite(mach_task_self(), fp, sizeof(pair),
                            (vm_address_t)pair, &read) ||
          read != sizeof(pair))
        break;
      s->pc[s->depth++] = pair[1] & 0x0000ffffffffffff;
      if (pair[0] <= fp) break;
      fp = pair[0];
    }
    atomic_store(&trace.count, at + 1);
  }
  thread_resume(trace.main_thread);
}

static void* Sampler(void* unused) {
  // Else it can be set aside while it holds the main thread stopped.
  pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
  for (;;) {
    usleep(200);
    TakeSample();
  }
  return NULL;
}

// Called on the main thread before any frame.
static void TraceStart(void) {
  const char* slow = getenv("FRAME_TRACE");
  if (!slow) return;
  trace.slow_ms = atof(slow);
  trace.samples = (Sample*)calloc(SAMPLES, sizeof(Sample));
  trace.main_thread = mach_thread_self();
  trace.collections = (int64_t(*)(void))dlsym(RTLD_DEFAULT, "engineCollections");
  pthread_t thread;
  pthread_create(&thread, NULL, Sampler, NULL);
}

static void TraceFrame(double wall, double cpu) {
  if (!trace.samples || trace.frame_count >= TRACED) return;
  int64_t now = trace.collections ? trace.collections() : 0;
  int i = trace.frame_count++;
  trace.frames[i].begin = trace.began;
  trace.frames[i].end = TraceNow();
  trace.frames[i].wall = wall;
  trace.frames[i].cpu = cpu;
  trace.frames[i].collections = now - trace.collected;
}

// Called as each frame is asked for, after TraceFrame.
static void TraceOpen(void) {
  if (!trace.samples) return;
  trace.began = TraceNow();
  trace.collected = trace.collections ? trace.collections() : 0;
}

static const char* Name(uintptr_t pc, char* out, size_t size) {
  Dl_info info;
  if (!dladdr((void*)pc, &info) || !info.dli_sname) return "?";
  const char* lib = strrchr(info.dli_fname, '/');
  snprintf(out, size, "%.110s [%s]", info.dli_sname,
           lib ? lib + 1 : info.dli_fname);
  return out;
}

typedef struct {
  char name[160];
  int count;
} Row;
static int MoreFirst(const void* a, const void* b) {
  return ((const Row*)b)->count - ((const Row*)a)->count;
}
static void Add(Row* rows, int* used, const char* name) {
  for (int i = 0; i < *used; i++)
    if (!strcmp(rows[i].name, name)) {
      rows[i].count++;
      return;
    }
  if (*used < 400) {
    snprintf(rows[*used].name, sizeof(rows[0].name), "%s", name);
    rows[(*used)++].count = 1;
  }
}

// Prints the frames of the load that were slow, with the functions that the
// samples of each found on top, and those of dartc's collector anywhere below.
static void TraceReport(void) {
  if (!trace.samples) return;
  static Row top[400], all[400];
  int slow = 0, collected = 0, slow_collected = 0;
  for (int f = 0; f < trace.frame_count; f++) {
    if (trace.frames[f].collections) collected++;
    if (trace.frames[f].wall < trace.slow_ms) continue;
    slow++;
    if (trace.frames[f].collections) slow_collected++;
  }
  printf("TRACE load %d: %d frames, %d with a collection; %d of %.1f ms or "
         "more, %d of them with a collection\n",
         trace.load, trace.frame_count, collected, slow, trace.slow_ms,
         slow_collected);
  for (int f = 0; f < trace.frame_count; f++) {
    if (trace.frames[f].wall < trace.slow_ms) continue;
    int used = 0, used_waiting = 0, n = 0, gc = 0, waiting = 0;
    uint64_t last = 0, gap = 0;
    for (int i = 0; i < atomic_load(&trace.count); i++) {
      Sample* s = &trace.samples[i];
      if (s->at < trace.frames[f].begin || s->at > trace.frames[f].end) continue;
      char text[160];
      if (last && s->at - last > gap) gap = s->at - last;
      last = s->at;
      n++;
      Add(top, &used, Name(s->pc[0], text, sizeof(text)));
      for (int d = 0; d < s->depth; d++) {
        const char* name = Name(s->pc[d], text, sizeof(text));
        if (strstr(name, "runtime.collect") || strstr(name, "runtime.markAll") ||
            strstr(name, "runtime.move") || strstr(name, "runtime.settle")) {
          gc++;
          break;
        }
      }
      if (s->state != TH_STATE_RUNNING) {  // blocked: keep who called
        waiting++;
        char stack[160] = "";
        size_t filled = 0;
        for (int d = 0; d < s->depth && d < 7 && filled < sizeof(stack) - 1;
             d++) {
          const char* name = Name(s->pc[d], text, sizeof(text));
          filled += snprintf(stack + filled, sizeof(stack) - filled, "%.34s < ",
                             name);
        }
        Add(all, &used_waiting, stack);
      }
    }
    qsort(top, used, sizeof(Row), MoreFirst);
    qsort(all, used_waiting, sizeof(Row), MoreFirst);
    printf("TRACE  frame %d: wall %.2f ms, cpu %.2f ms, collections %lld; "
           "%d samples, %d blocked, %d in the collector, longest gap %.1f ms\n",
           f, trace.frames[f].wall, trace.frames[f].cpu,
           (long long)trace.frames[f].collections, n, waiting, gc, gap / 1e6);
    for (int i = 0; i < used && i < 4; i++)
      printf("TRACE      %3d  %s\n", top[i].count, top[i].name);
    for (int i = 0; i < used_waiting && i < 4; i++)
      printf("TRACE  blocked %3d  %s\n", all[i].count, all[i].name);
  }
}

// Starts the records of a load anew.
static void TraceLoad(int load) {
  trace.load = load;
  trace.frame_count = 0;
  atomic_store(&trace.count, 0);
}
