// Stands in for Flutter's engine for a small app of widgets: it adds a view,
// runs frames when Dart asks, provides the native functions that compositing,
// rectangles and text (text.c) need, and draws each scene into a PNG.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <ImageIO/ImageIO.h>
#include <math.h>
#include <malloc/malloc.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef void *DartHandle;

// CoreText leaves some objects to be released by such a pool, which every
// turn of a real run loop has.
void *objc_autoreleasePoolPush(void);
void objc_autoreleasePoolPop(void *pool);

// Exported by the Dart library.
void poc_start(void);
void poc_tap(void);
void poc_frame(int64_t microseconds, int64_t number);

// Given by the Dart library.
static void (*set_address)(DartHandle, intptr_t);
static void (*read_color)(DartHandle, float *);
static DartHandle (*nothing)(void);
static intptr_t (*get_address)(DartHandle);
static intptr_t (*read_string)(DartHandle, uint8_t *, intptr_t);
static void (*read_ints)(DartHandle, int32_t *, intptr_t);
static DartHandle (*no_boxes)(void);

void host_init(void (*set)(DartHandle, intptr_t),
               void (*color)(DartHandle, float *), DartHandle (*none)(void),
               intptr_t (*get)(DartHandle),
               intptr_t (*string)(DartHandle, uint8_t *, intptr_t),
               void (*ints)(DartHandle, int32_t *, intptr_t),
               DartHandle (*boxes)(void)) {
  no_boxes = boxes;
  read_string = string;
  read_ints = ints;
  get_address = get;
  set_address = set;
  read_color = color;
  nothing = none;
}

enum { WIDTH = 400, HEIGHT = 300, MOST = 2048, DEEPEST = 64 };

// A filled rectangle, or the lines of a paragraph within one.
typedef struct {
  double left, top, right, bottom;
  float rgba[4];
  struct Lines *lines;
} Rectangle;

typedef struct {
  int count;
  Rectangle rectangles[MOST];
} Picture;

typedef struct {
  double left, top, right, bottom;
} Clip;

typedef struct {
  double dx, dy;
  Clip clip;
  const Picture *picture;
} Placed;

// What was added between the push of a layer and its pop, for a later frame
// that has not changed it to add again.
typedef struct {
  int count;
  Placed placed[];
} Layer;

typedef struct {
  double dx, dy;
  Clip clip;
  int first;
  Layer **keep;
} Level;

typedef struct {
  int count, depth;
  Level levels[DEEPEST];
  Placed placed[MOST];
} Scene;

static Scene builder;
static int scenes_drawn, frame_wanted, quiet;
static const char *output = "start";
// Of the last scene: how many rectangles it shows, and the first narrow one.
static int shown;
static double first_width;
static float first_color[3];

#define NAMED(name) __asm__("_" name)

static Rectangle *add_item(Picture *picture) {
  if (picture->count == MOST) abort();
  return &picture->rectangles[picture->count++];
}

#include "text.c"

void schedule_frame(void) NAMED("PlatformConfigurationNativeApi::ScheduleFrame");
void recorder_create(DartHandle) NAMED("PictureRecorder::Create");
void canvas_create(DartHandle, Picture *, double, double, double,
                   double) NAMED("Canvas::Create");
void draw_rect(Picture *, double, double, double, double, DartHandle,
               DartHandle) NAMED("Canvas::drawRect");
void recorder_end(Picture *, DartHandle) NAMED("PictureRecorder::endRecording");
void picture_dispose(Picture *) NAMED("Picture::dispose");
void builder_create(DartHandle) NAMED("SceneBuilder::Create");
void push_transform(Scene *, DartHandle, DartHandle,
                    DartHandle) NAMED("SceneBuilder::pushTransformHandle");
void push_offset(Scene *, DartHandle, double, double,
                 DartHandle) NAMED("SceneBuilder::pushOffset");
void add_picture(Scene *, double, double, const Picture *,
                 int32_t) NAMED("SceneBuilder::addPicture");
void pop(Scene *) NAMED("SceneBuilder::pop");
void build(Scene *, DartHandle) NAMED("SceneBuilder::build");
void render(int64_t, const Scene *, double,
            double) NAMED("PlatformConfigurationNativeApi::Render");
void scene_dispose(Scene *) NAMED("Scene::dispose");
void push_clip_rect(Scene *, DartHandle, double, double, double, double,
                    int32_t, DartHandle) NAMED("SceneBuilder::pushClipRect");
void add_retained(Scene *, DartHandle) NAMED("SceneBuilder::addRetained");
void layer_dispose(Layer **) NAMED("EngineLayer::dispose");

int64_t root_isolate_token(void)
    NAMED("PlatformConfigurationNativeApi::GetRootIsolateToken");
int64_t root_isolate_token(void) { return 1; }

// Nobody listens: there is no platform below this host, so no message of the
// app is ever answered.
DartHandle send_platform_message(DartHandle, DartHandle, DartHandle)
    NAMED("PlatformConfigurationNativeApi::SendPlatformMessage");
DartHandle send_platform_message(DartHandle name, DartHandle callback,
                                 DartHandle data) {
  return nothing();
}

void schedule_frame(void) { frame_wanted = 1; }

void recorder_create(DartHandle self) {
  Picture *picture = malloc(sizeof *picture);
  picture->count = 0;
  set_address(self, (intptr_t)picture);
}

// The canvas of a recorder draws straight into its picture.
void canvas_create(DartHandle self, Picture *picture, double l, double t,
                   double r, double b) {
  set_address(self, (intptr_t)picture);
}

void draw_rect(Picture *picture, double l, double t, double r, double b,
               DartHandle objects, DartHandle data) {
  Rectangle *next = add_item(picture);
  *next = (Rectangle){l, t, r, b, {0}, NULL};
  read_color(data, next->rgba);
}

void recorder_end(Picture *picture, DartHandle out) {
  set_address(out, (intptr_t)picture);
}

void picture_dispose(Picture *picture) {
  for (int i = 0; i < picture->count; i++)
    release_lines(picture->rectangles[i].lines);
  free(picture);
}

void builder_create(DartHandle self) {
  builder.count = builder.depth = 0;
  builder.levels[0] = (Level){0, 0, {0, 0, WIDTH, HEIGHT}, 0, NULL};
  set_address(self, (intptr_t)&builder);
}

// An engine layer keeps in its object the address of a pointer to what it holds.
static Level *push(Scene *scene, DartHandle layer, double dx, double dy) {
  if (scene->depth == DEEPEST - 1) abort();
  Level *under = &scene->levels[scene->depth++], *level = under + 1;
  *level = (Level){under->dx + dx, under->dy + dy, under->clip, scene->count,
                   calloc(1, sizeof(Layer *))};
  set_address(layer, (intptr_t)level->keep);
  return level;
}

// The only transform here is that of the view, whose pixel ratio is 1.
void push_transform(Scene *scene, DartHandle layer, DartHandle matrix,
                    DartHandle old) {
  push(scene, layer, 0, 0);
}

void push_offset(Scene *scene, DartHandle layer, double dx, double dy,
                 DartHandle old) {
  push(scene, layer, dx, dy);
}

void push_clip_rect(Scene *scene, DartHandle layer, double l, double r,
                    double t, double b, int32_t behavior, DartHandle old) {
  Level *level = push(scene, layer, 0, 0);
  Clip *clip = &level->clip;
  if (l + level->dx > clip->left) clip->left = l + level->dx;
  if (t + level->dy > clip->top) clip->top = t + level->dy;
  if (r + level->dx < clip->right) clip->right = r + level->dx;
  if (b + level->dy < clip->bottom) clip->bottom = b + level->dy;
}

static void add_placed(Scene *scene, Placed placed) {
  if (scene->count == MOST) abort();
  scene->placed[scene->count++] = placed;
}

void add_picture(Scene *scene, double dx, double dy, const Picture *picture,
                 int32_t hints) {
  Level *level = &scene->levels[scene->depth];
  add_placed(scene, (Placed){level->dx + dx, level->dy + dy, level->clip,
                             picture});
}

// What a layer keeps is relative to what is around it. A side that is clipped
// only from around it is left open, to be clipped by where it is added again.
static double kept_side(double side, double around, double from, double open) {
  return side == around ? open : side - from;
}

void pop(Scene *scene) {
  Level *level = &scene->levels[scene->depth], *under = level - 1;
  int count = scene->count - level->first;
  Layer *kept = malloc(sizeof *kept + count * sizeof(Placed));
  kept->count = count;
  for (int i = 0; i < count; i++) {
    kept->placed[i] = scene->placed[level->first + i];
    kept->placed[i].dx -= under->dx;
    kept->placed[i].dy -= under->dy;
    Clip *clip = &kept->placed[i].clip, around = under->clip;
    clip->left = kept_side(clip->left, around.left, under->dx, -INFINITY);
    clip->top = kept_side(clip->top, around.top, under->dy, -INFINITY);
    clip->right = kept_side(clip->right, around.right, under->dx, INFINITY);
    clip->bottom = kept_side(clip->bottom, around.bottom, under->dy, INFINITY);
  }
  *level->keep = kept;
  scene->depth--;
}

void add_retained(Scene *scene, DartHandle layer) {
  const Layer *kept = *(Layer **)get_address(layer);
  Level *level = &scene->levels[scene->depth];
  for (int i = 0; i < kept->count; i++) {
    Placed placed = kept->placed[i];
    placed.dx += level->dx;
    placed.dy += level->dy;
    Clip own = placed.clip, around = level->clip;
    placed.clip = (Clip){fmax(own.left + level->dx, around.left),
                         fmax(own.top + level->dy, around.top),
                         fmin(own.right + level->dx, around.right),
                         fmin(own.bottom + level->dy, around.bottom)};
    add_placed(scene, placed);
  }
}

void layer_dispose(Layer **layer) {
  if (!layer) return;
  free(*layer);
  free(layer);
}

void build(Scene *scene, DartHandle out) {
  // Only what is in use is copied.
  size_t used = offsetof(Scene, placed) + scene->count * sizeof(Placed);
  Scene *built = malloc(used);
  memcpy(built, scene, used);
  set_address(out, (intptr_t)built);
}

void scene_dispose(Scene *scene) { free(scene); }

void render(int64_t view, const Scene *scene, double width, double height) {
  shown = 0;
  first_width = 0;
  for (int i = 0; i < scene->count; i++) {
    const Placed *placed = &scene->placed[i];
    for (int j = 0; j < placed->picture->count; j++) {
      const Rectangle *r = &placed->picture->rectangles[j];
      if (placed->dy + r->bottom <= placed->clip.top ||
          placed->dy + r->top >= placed->clip.bottom)
        continue;
      shown++;
      if (!first_width && r->right - r->left < WIDTH) {
        first_width = r->right - r->left;
        memcpy(first_color, r->rgba, sizeof first_color);
      }
    }
  }
  if (quiet) {
    scenes_drawn++;
    return;
  }
  CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef context = CGBitmapContextCreate(
      NULL, WIDTH, HEIGHT, 8, 0, space, kCGImageAlphaPremultipliedLast);
  // Flutter counts y downwards, CoreGraphics upwards.
  CGContextTranslateCTM(context, 0, HEIGHT);
  CGContextScaleCTM(context, 1, -1);
  int rectangles = 0;
  for (int i = 0; i < scene->count; i++) {
    const Placed *placed = &scene->placed[i];
    for (int j = 0; j < placed->picture->count; j++, rectangles++) {
      const Rectangle *r = &placed->picture->rectangles[j];
      CGContextSaveGState(context);
      const Clip *clip = &placed->clip;
      CGContextClipToRect(context, CGRectMake(clip->left, clip->top,
                                              clip->right - clip->left,
                                              clip->bottom - clip->top));
      if (r->lines) {
        draw_lines(context, r->lines, placed->dx + r->left,
                   placed->dy + r->top);
      } else {
        CGContextSetRGBFillColor(context, r->rgba[0], r->rgba[1], r->rgba[2],
                                 r->rgba[3]);
        CGContextFillRect(context,
                          CGRectMake(placed->dx + r->left, placed->dy + r->top,
                                     r->right - r->left, r->bottom - r->top));
      }
      CGContextRestoreGState(context);
    }
  }
  char path[64];
  snprintf(path, sizeof path, "%s.png", output);
  CGImageRef image = CGBitmapContextCreateImage(context);
  CFURLRef url = CFURLCreateFromFileSystemRepresentation(
      NULL, (const UInt8 *)path, strlen(path), false);
  CGImageDestinationRef to =
      CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, NULL);
  CGImageDestinationAddImage(to, image, NULL);
  if (!CGImageDestinationFinalize(to)) abort();
  CFRelease(to);
  CFRelease(url);
  CGImageRelease(image);
  CGContextRelease(context);
  CGColorSpaceRelease(space);
  scenes_drawn++;
  printf("scene of %.0fx%.0f drawn into %s: %d pictures, %d rectangles\n",
         width, height, path, scene->count, rectangles);
}

static void run_wanted_frame(void) {
  static int number;
  if (!frame_wanted) return;
  frame_wanted = 0;
  number++;
  poc_frame(number * 16667, number);
}

int main(void) {
  setvbuf(stdout, NULL, _IONBF, 0);
  puts("starting the app");
  // runApp draws its first frame from the event loop, which this call drains.
  poc_start();
  run_wanted_frame();
  for (int tap = 1; tap <= 2; tap++) {
    static char name[16];
    snprintf(name, sizeof name, "tap%d", tap);
    output = name;
    printf("tap %d\n", tap);
    poc_tap();
    run_wanted_frame();
  }
  printf("%d scenes drawn\n", scenes_drawn);
  // Many rebuilds without drawing, to time Dart and to let the collector run.
  const char *asked = getenv("FRAMES");
  int frames = asked ? atoi(asked) : 100000, before = scenes_drawn;
  quiet = 1;
  malloc_statistics_t early, late;
  malloc_zone_statistics(NULL, &early);
  struct timespec from, to;
  clock_gettime(CLOCK_MONOTONIC, &from);
  for (int i = 0; i < frames; i++) {
    void *pool = objc_autoreleasePoolPush();
    poc_tap();
    run_wanted_frame();
    objc_autoreleasePoolPop(pool);
  }
  clock_gettime(CLOCK_MONOTONIC, &to);
  malloc_zone_statistics(NULL, &late);
  printf("C memory grew %+.1f MB, %+d blocks\n",
         (late.size_in_use - (double)early.size_in_use) / 1048576,
         (int)late.blocks_in_use - (int)early.blocks_in_use);
  printf("%d more frames drew %d scenes: %.1f microseconds each\n", frames,
         scenes_drawn - before,
         ((to.tv_sec - from.tv_sec) * 1e9 + to.tv_nsec - from.tv_nsec) / 1e3 /
             frames);
  return scenes_drawn ? 0 : 1;
}
