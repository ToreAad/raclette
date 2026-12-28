/* pixels.c: the functions of OpenGL ES, and of WebGL, that do not take a pixel as raclette has it, #xRRGGBBAA. */

#include <GLES3/gl3.h>
#include <stdint.h>
#include <stdlib.h>

#define GL_UNSIGNED_INT_8_8_8_8 0x8035

static void turn(const uint32_t *from, uint32_t *to, size_t count) {
  for (size_t i = 0; i < count; i++) to[i] = __builtin_bswap32(from[i]);
}

void raclette_glTexImage2D(uint32_t target, int level, int internal, int width, int height, int border,
                           uint32_t format, uint32_t type, const void *pixels) {
  uint32_t *turned = NULL;
  if (type == GL_UNSIGNED_INT_8_8_8_8) {
    turned = malloc((size_t)4 * width * height);
    turn(pixels, turned, (size_t)width * height);
    type = GL_UNSIGNED_BYTE;
  }
  glTexImage2D(target, level, internal, width, height, border, format, type, turned ? turned : pixels);
  free(turned);
}

void raclette_glReadPixels(int x, int y, int width, int height, uint32_t format, uint32_t type, void *pixels) {
  if (type == GL_UNSIGNED_INT_8_8_8_8) {
    glReadPixels(x, y, width, height, format, GL_UNSIGNED_BYTE, pixels);
    turn(pixels, pixels, (size_t)width * height);
  } else glReadPixels(x, y, width, height, format, type, pixels);
}
