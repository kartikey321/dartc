// What window.m measures with --measure: startup, memory, and for each frame
// how long the main thread (platform and UI, so all of the app's Dart) was busy.
#include <mach/mach.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#include "gc_stats.h"
#include "trace.h"

#define FRAMES 8000  // the most of a load; MEASURE_FRAMES sets how many
static struct {
  double wall[FRAMES], cpu[FRAMES];  // ms of the main thread, for each frame
  uint64_t busy_wall, busy_cpu;      // ns, since the last vsync
  // The task that builds the frame, which is the one that asks for the next
  // vsync, and all other tasks: among them the engine's idle notice.
  double frame[FRAMES], other[FRAMES];
  uint64_t frame_wall;
  int count;
  bool open;  // a frame has been asked for since recording began
} record;
static atomic_bool recording;
static atomic_int late;

static uint64_t WallNow(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
static uint64_t CpuNow(void) {
  return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
}

// Called as a frame is asked for: what the main thread did since the last one
// was that frame's.
static void NextFrame(void) {
  if (atomic_load(&recording)) {
    if (record.open && record.count < FRAMES) {
      record.wall[record.count] = record.busy_wall / 1e6;
      record.frame[record.count] = record.frame_wall / 1e6;
      record.other[record.count] =
          (record.busy_wall - record.frame_wall) / 1e6;
      record.cpu[record.count++] = record.busy_cpu / 1e6;
      TraceFrame(record.busy_wall / 1e6, record.busy_cpu / 1e6);
      GcFrame(record.busy_wall / 1e6, record.busy_cpu / 1e6);
    }
    record.open = true;
    TraceOpen();
    GcOpen();
  }
  record.busy_wall = record.busy_cpu = record.frame_wall = 0;
}

static int Ascending(const void* a, const void* b) {
  double x = *(const double*)a, y = *(const double*)b;
  return (x > y) - (x < y);
}
static double At(double* sorted, int count, double share) {
  return sorted[(int)(share * (count - 1) + 0.5)];
}

// The process's footprint as Activity Monitor has it, now and at most.
static double FootprintMb(double* peak) {
  task_vm_info_data_t info;
  mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
  if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count))
    return -1;
  if (peak) *peak = info.ledger_phys_footprint_peak / 1048576.0;
  return info.phys_footprint / 1048576.0;
}

static double ProcessCpuMs(void) {
  struct rusage use;
  getrusage(RUSAGE_SELF, &use);
  return (use.ru_utime.tv_sec + use.ru_stime.tv_sec) * 1e3 +
         (use.ru_utime.tv_usec + use.ru_stime.tv_usec) / 1e3;
}

// Milliseconds since the process was started.
static double SinceStartMs(void) {
  int name[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()};
  struct kinfo_proc process;
  size_t size = sizeof(process);
  struct timeval now;
  if (sysctl(name, 4, &process, &size, NULL, 0)) return -1;
  gettimeofday(&now, NULL);
  return (now.tv_sec - process.kp_proc.p_starttime.tv_sec) * 1e3 +
         (now.tv_usec - process.kp_proc.p_starttime.tv_usec) / 1e3;
}
