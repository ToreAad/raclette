/* raclette.c: begins a Lisp program on Android. SDL's Java calls SDL_main, in a thread of
 * its own, with the name of the Lisp function to call and the directories of the program. */

#include <ecl/ecl.h>
#include <android/log.h>
#include <jni.h>
#include <string.h>
#include <unistd.h>
#include "raclette.h"
#include <SDL3/SDL_main.h>

extern void init_raclette_lisp(cl_object);

void raclette_log(const char *text) { __android_log_write(ANDROID_LOG_INFO, "raclette", text); }

void raclette_show_error(const char *text) {
  SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "The program ended", text, NULL);
}

void raclette_ground_is_light(int light) {
  JNIEnv *env = SDL_GetAndroidJNIEnv();
  jobject activity = SDL_GetAndroidActivity();
  jclass class = (*env)->GetObjectClass(env, activity);
  jmethodID method = (*env)->GetMethodID(env, class, "showGroundIsLight", "(Z)V");
  if (method) (*env)->CallVoidMethod(env, activity, method, (jboolean)(light != 0));
  if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
  (*env)->DeleteLocalRef(env, class);
  (*env)->DeleteLocalRef(env, activity);
}

/* SDL does not queue the events of a program that loses the screen or gets it again: only a
 * watcher hears of them. This one queues them, under numbers of its own. */
static bool watch(void *data, SDL_Event *event) {
  Uint32 type = event->type == SDL_EVENT_WILL_ENTER_BACKGROUND ? SDL_EVENT_USER + 1
              : event->type == SDL_EVENT_DID_ENTER_FOREGROUND ? SDL_EVENT_USER + 2 : 0;
  if (type) {
    SDL_Event ours;
    SDL_zero(ours);
    ours.type = type;
    SDL_PushEvent(&ours);
  }
  return true;
}

void raclette_watch(void) { SDL_AddEventWatch(watch, NULL); }

/* main function, directory of the program, directory for its data */
int main(int argc, char **argv) {
  if (argc < 4) { raclette_log("error: too few arguments"); return 1; }
  chdir(argv[2]);
  setenv("HOME", argv[3], 1);
  setenv("RACLETTE_DATA", argv[3], 1);

  /* Java handles the signals of this process, and ECL must not take them from it. */
  static const int ours[] = { ECL_OPT_TRAP_SIGSEGV, ECL_OPT_TRAP_SIGFPE, ECL_OPT_TRAP_SIGINT, ECL_OPT_TRAP_SIGILL,
                              ECL_OPT_TRAP_SIGBUS, ECL_OPT_TRAP_SIGPIPE, ECL_OPT_SIGNAL_HANDLING_THREAD };
  for (size_t i = 0; i < sizeof ours / sizeof *ours; i++) ecl_set_option(ours[i], 0);

  char *lisp_argv[] = { argv[0], NULL };
  cl_boot(1, lisp_argv);
  ecl_init_module(NULL, init_raclette_lisp);
  cl_object name = ecl_make_simple_base_string(argv[1], -1);
  cl_object ended = cl_funcall(2, cl_symbol_function(ecl_make_symbol("START-PROGRAM", "RACLETTE")), name);
  return ended == ECL_NIL;
}

/* From Java, in another thread: hand Lisp to the thread of the window, as an event. */
JNIEXPORT void JNICALL Java_org_raclette_RacletteActivity_evaluate(JNIEnv *env, jclass class, jbyteArray octets) {
  jsize length = (*env)->GetArrayLength(env, octets);
  char *text = malloc(length + 1);
  (*env)->GetByteArrayRegion(env, octets, 0, length, (jbyte *)text);
  text[length] = 0;
  SDL_Event event;
  SDL_zero(event);
  event.type = SDL_EVENT_USER;
  event.user.data1 = text;
  if (!SDL_PushEvent(&event)) free(text);
}
