// Drives features.dart the way an engine would: pointers, frames with their
// times, and a clock that the app waits on.
#define main counter_main
#include "host.c"
#undef main

void features_start(void);
void features_pointer(int32_t down, double x, double y, int64_t microseconds);
int32_t features_taps(void);
void features_scroll(double offset);
void features_later(int32_t milliseconds);
int64_t features_run(void);

static double now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

static int64_t clock_us;
// The longest that the host had to wait for Dart to give control back.
static double longest;

static void timed(double from) {
  double took = now() - from;
  if (took > longest) longest = took;
}

// Runs what is due and the frames that the app asks for, until it asks for
// nothing more right now. Gives the time until its next timer, or -1.
static int64_t turn(int *frames) {
  for (int i = 0; i < 1000; i++) {
    double from = now();
    int64_t wait = features_run();
    timed(from);
    if (frame_wanted) {
      frame_wanted = 0;
      if (frames) ++*frames;
      clock_us += 16667;
      from = now();
      poc_frame(clock_us, i);
      timed(from);
    } else if (wait != 0) {
      return wait;
    }
  }
  return 0;
}

static int settle(void) {
  int frames = 0;
  turn(&frames);
  return frames;
}

static void pointer(int down, double x, double y) {
  double from = now();
  features_pointer(down, x, y, clock_us);
  timed(from);
}

static void scroll_to(double offset) {
  double from = now();
  features_scroll(offset);
  timed(from);
}

int main(void) {
  setvbuf(stdout, NULL, _IONBF, 0);
  quiet = 1;
  double from = now();
  features_start();
  timed(from);
  settle();
  printf("start: %.1f ms to the first frames, %d rectangles shown\n",
         now() - from, shown);

  pointer(1, 200, 30);
  clock_us += 50000;
  pointer(0, 200, 30);
  int frames = settle();
  printf("tap: %d taps, animation of %d frames, box now %.0f wide\n",
         features_taps(), frames, first_width);

  quiet = 0;
  output = "list";
  scroll_to(1020);
  settle();
  quiet = 1;

  longest = 0;
  int SCROLLS = getenv("SCROLLS") ? atoi(getenv("SCROLLS")) : 3000;
  from = now();
  for (int i = 1; i <= SCROLLS; i++) {
    scroll_to(1020 + 8 * i);
    settle();
  }
  printf("scrolling: %d frames of 8 px, %.1f microseconds each, %d shown\n",
         SCROLLS, (now() - from) * 1e3 / SCROLLS, shown);

  from = now();
  features_later(500);
  double call = now() - from;
  timed(from);
  int turns = 0;
  for (; turns < 100 && first_color[0] < 0.8; turns++) {
    int64_t wait = turn(NULL);
    if (first_color[0] > 0.8 || wait < 0) break;
    struct timespec sleep = {wait / 1000000000, wait % 1000000000};
    nanosleep(&sleep, NULL);
    turn(NULL);
  }
  printf("waiting: the call took %.1f ms; the box turned %s after %.0f ms\n",
         call, first_color[0] > 0.8 && first_color[2] < 0.5 ? "pink" : "nothing",
         now() - from);
  printf("longest time that the host waited for Dart: %.1f ms\n", longest);
  return 0;
}
