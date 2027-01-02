// Saves a frame as a PNG. Both hosts use it, so that their files can be
// compared byte for byte.
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <stdbool.h>
#include <string.h>

static bool SavePng(const char* path, const void* pixels, size_t row_bytes,
                    size_t height) {
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef context = CGBitmapContextCreate(
      (void*)pixels, row_bytes / 4, height, 8, row_bytes, space,
      kCGImageAlphaPremultipliedLast);  // the engine's pixels are RGBA
  CGImageRef image = CGBitmapContextCreateImage(context);
  CFURLRef url = CFURLCreateFromFileSystemRepresentation(
      NULL, (const UInt8*)path, strlen(path), false);
  CGImageDestinationRef file =
      CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, NULL);
  CGImageDestinationAddImage(file, image, NULL);
  bool saved = CGImageDestinationFinalize(file);
  CFRelease(file);
  CFRelease(url);
  CGImageRelease(image);
  CGContextRelease(context);
  CGColorSpaceRelease(space);
  return saved;
}
