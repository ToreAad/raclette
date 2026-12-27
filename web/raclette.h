/* raclette.h: the C that raclette's Lisp calls in a web page. See raclette.c. */

#include <stdint.h>
#include <stdlib.h>
#include <GLES3/gl3.h>

void raclette_glTexImage2D(uint32_t target, int level, int internal, int width, int height, int border,
                           uint32_t format, uint32_t type, const void *pixels);
void raclette_glReadPixels(int x, int y, int width, int height, uint32_t format, uint32_t type, void *pixels);

/* Text has 32 bits to a character, and comes with its length. */
int page_open(const void *title, int length, int width, int height, int resizable, int samples);
void page_set(const void *what, int what_length, const void *value, int length);
int page_sound_queued(void);
void page_queue_sound(const void *samples, int length);
void page_close(void);
