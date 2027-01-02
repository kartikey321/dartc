// The touches that both hosts send, and when they take a picture. A screen of
// 400x600 logical pixels at a pixel ratio of 1.
#pragma once

#include <stdint.h>

typedef enum { kTouchAdd, kTouchDown, kTouchMove, kTouchUp, kTouchRemove } Phase;

typedef struct {
  Phase phase;
  double x, y;
  int ms;  // since the step began, as the touch tells it
} Touch;

// The touches of a step arrive at once, so that no real time passes within a
// gesture. Then frames are drawn, and the last one is the picture.
typedef struct {
  const char* picture;
  const Touch* touches;
  int count;
  int frames;  // 0: until a second passes without one
} Step;

static const Touch kTap[] = {
    {kTouchAdd, 200, 116, 0},
    {kTouchDown, 200, 116, 0},
    {kTouchUp, 200, 116, 50},
    {kTouchRemove, 200, 116, 50},
};

// Up by 200 pixels, and held still before letting go.
static const Touch kDrag[] = {
    {kTouchAdd, 200, 500, 0},     {kTouchDown, 200, 500, 0},
    {kTouchMove, 200, 470, 16},   {kTouchMove, 200, 430, 32},
    {kTouchMove, 200, 390, 48},   {kTouchMove, 200, 350, 64},
    {kTouchMove, 200, 300, 80},   {kTouchMove, 200, 300, 180},
    {kTouchMove, 200, 300, 280},  {kTouchMove, 200, 300, 380},
    {kTouchUp, 200, 300, 400},    {kTouchRemove, 200, 300, 400},
};

// Fast, and let go while moving.
static const Touch kFling[] = {
    {kTouchAdd, 200, 500, 0},    {kTouchDown, 200, 500, 0},
    {kTouchMove, 200, 470, 8},   {kTouchMove, 200, 430, 16},
    {kTouchMove, 200, 390, 24},  {kTouchMove, 200, 350, 32},
    {kTouchUp, 200, 350, 40},    {kTouchRemove, 200, 350, 40},
};

#define TOUCHES(list) list, (int)(sizeof(list) / sizeof(list[0]))

static const Step kSteps[] = {
    {"1-start", 0, 0, 0},
    {"2-tapping", TOUCHES(kTap), 6},
    {"3-tapped", 0, 0, 0},
    {"4-dragged", TOUCHES(kDrag), 0},
    {"5-flinging", TOUCHES(kFling), 8},
    {"6-flung", 0, 0, 0},
};
static const int kStepCount = (int)(sizeof(kSteps) / sizeof(kSteps[0]));

// Both hosts give frame n this time, and touches of step s these.
static inline int64_t FrameMicroseconds(int n) { return 1000000 + n * 16667LL; }
static inline int64_t TouchMicroseconds(int step, int ms) {
  return 1000000 + step * 10000000LL + ms * 1000LL;
}
