/* raclette.c: between raclette's Lisp (web/window.lisp) and the page (raclette.js).
 *
 * Starts ECL, and gives the page three functions to call. Strings cross as 32
 * bits to a character, as ECL has them, so nothing is encoded or decoded. */

#include <ecl/ecl.h>
#include <emscripten.h>
#include <emscripten/html5.h>
#include <string.h>
#include "raclette.h"

extern void init_raclette_lisp(cl_object);

/* What Lisp calls; the object Module.page is made in raclette.js. */

EM_JS(void, page_prepare, (const void *title, int length, int width, int height, int resizable), {
  Module.page.open(String.fromCodePoint(...HEAPU32.subarray(title >> 2, (title >> 2) + length)), width, height, !!resizable);
});
EM_JS(void, page_set, (const void *what, int what_length, const void *value, int length), {
  const text = (at, n) => Array.from(HEAPU32.subarray(at >> 2, (at >> 2) + n), (c) => String.fromCodePoint(c)).join("");
  Module.page.set(text(what, what_length), text(value, length));
});
EM_JS(int, page_sound_queued, (void), { return Module.page.soundQueued(); });
EM_JS(void, page_queue_sound, (const void *samples, int length), {
  Module.page.queueSound(HEAPF32.subarray(samples >> 2, (samples >> 2) + length));
});
EM_JS(void, page_close, (void), { Module.page.close(); });

int page_open(const void *title, int length, int width, int height, int resizable, int samples) {
  static EMSCRIPTEN_WEBGL_CONTEXT_HANDLE context = 0;
  page_prepare(title, length, width, height, resizable);
  if (!context) {
    EmscriptenWebGLContextAttributes attributes;
    emscripten_webgl_init_context_attributes(&attributes);
    attributes.majorVersion = 2;
    attributes.alpha = 0;
    attributes.depth = 1;
    attributes.antialias = samples > 0;
    context = emscripten_webgl_create_context("#raclette", &attributes);
    if (context <= 0) { context = 0; return 0; }
  }
  return emscripten_webgl_make_context_current(context) == EMSCRIPTEN_RESULT_SUCCESS;
}

/* What the page calls. */

/* The stack of the browser may run out before the one ECL watches, and then the call ends in JavaScript
 * with nothing unwound. So where the stacks of Lisp were is kept, for the page to put them back. */
static struct { cl_index bindings; struct ecl_frame *frames; struct ecl_ihs_frame *history; cl_object *values; } before;

EMSCRIPTEN_KEEPALIVE void raclette_recover(void) {
  cl_env_ptr env = ecl_process_env();
  ecl_bds_unwind(env, before.bindings);
  env->frs_stack.top = before.frames;
  env->ihs_stack.top = before.history;
  env->run_stack.top = before.values;
}

static int call(const char *name, const uint32_t *text, int length) {
  cl_env_ptr env = ecl_process_env();
  before.bindings = env->bds_stack.top - env->bds_stack.org;
  before.frames = env->frs_stack.top;
  before.history = env->ihs_stack.top;
  before.values = env->run_stack.top;
  cl_object string = ecl_alloc_simple_extended_string(length);
  memcpy(string->string.self, text, 4 * length);
  return cl_funcall(2, cl_symbol_function(ecl_make_symbol(name, "RACLETTE")), string) != ECL_NIL;
}

EMSCRIPTEN_KEEPALIVE int raclette_start(const uint32_t *name, int length) { return call("WEB-START", name, length); }
EMSCRIPTEN_KEEPALIVE int raclette_step(const uint32_t *events, int length) { return call("WEB-STEP", events, length); }
EMSCRIPTEN_KEEPALIVE int raclette_evaluate(const uint32_t *text, int length) { return call("WEB-EVALUATE", text, length); }

int main(int argc, char **argv) {
  /* ECL keeps 32 kB of the stack for what a stack that is full needs, and here the interpreter alone takes
   * 9 kB for each call, with all its pointers on the stack: see nix/web.nix. */
  ecl_set_option(ECL_OPT_C_STACK_SAFETY_AREA, 256 * 1024);
  cl_boot(argc, argv);
  /* The ECL that compiled the Lisp has threads, and its DEFSTRUCT calls
   * MP:REMCAS, which has nothing to do in this one. */
  cl_eval(c_string_to_object("(unless (fboundp 'mp::remcas)"
                             "  (setf (fdefinition 'mp::remcas) (lambda (symbol) (declare (ignore symbol)) nil)))"));
  ecl_init_module(NULL, init_raclette_lisp);
  emscripten_exit_with_live_runtime();
  return 0;
}
