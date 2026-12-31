/* raclette.h: the C that raclette's Lisp calls on Android. See raclette.c. */

#include <stdint.h>
#include <stdlib.h>
#include <GLES3/gl3.h>
#include <SDL3/SDL.h>

void raclette_glTexImage2D(uint32_t target, int level, int internal, int width, int height, int border,
                           uint32_t format, uint32_t type, const void *pixels);
void raclette_glReadPixels(int x, int y, int width, int height, uint32_t format, uint32_t type, void *pixels);

void raclette_log(const char *text);
void raclette_show_error(const char *text);
void raclette_ground_is_light(int light);
void raclette_share_file(const char *path, const char *type, const char *title);
void raclette_choose_file(void);
void raclette_watch(void);
int raclette_keep_context(int keep);
