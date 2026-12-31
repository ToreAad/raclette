/* raclette.c: begins a Lisp program on Android. SDL's Java calls SDL_main, in a thread of
 * its own, with the name of the Lisp function to call and the directories of the program. */

#ifndef RACLETTE_SBCL
#include <ecl/ecl.h>
#endif
#include <android/asset_manager_jni.h>
#include <android/log.h>
#include <EGL/egl.h>
#include <jni.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include "raclette.h"
#include <SDL3/SDL_main.h>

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

/* Text goes to Java as octets, since what JNI makes strings of is not quite UTF-8. */
static jbyteArray octets(JNIEnv *env, const char *text) {
  jsize length = strlen(text);
  jbyteArray array = (*env)->NewByteArray(env, length);
  if (array) (*env)->SetByteArrayRegion(env, array, 0, length, (const jbyte *)text);
  return array;
}

/* Say in the log what went wrong in Java, and go on. */
static void clear_exception(JNIEnv *env) {
  if (!(*env)->ExceptionCheck(env)) return;
  (*env)->ExceptionDescribe(env);
  (*env)->ExceptionClear(env);
}

void raclette_share_file(const char *path, const char *type, const char *title) {
  JNIEnv *env = SDL_GetAndroidJNIEnv();
  if ((*env)->PushLocalFrame(env, 8)) { clear_exception(env); return; }
  jobject activity = SDL_GetAndroidActivity();
  jmethodID method = (*env)->GetMethodID(env, (*env)->GetObjectClass(env, activity), "shareFile", "([B[B[B)V");
  if (method) (*env)->CallVoidMethod(env, activity, method, octets(env, path), octets(env, type), octets(env, title));
  clear_exception(env);
  (*env)->PopLocalFrame(env, NULL);
}

void raclette_choose_file(void) {
  JNIEnv *env = SDL_GetAndroidJNIEnv();
  if ((*env)->PushLocalFrame(env, 8)) { clear_exception(env); return; }
  jobject activity = SDL_GetAndroidActivity();
  jmethodID method = (*env)->GetMethodID(env, (*env)->GetObjectClass(env, activity), "chooseFile", "()V");
  if (method) (*env)->CallVoidMethod(env, activity, method);
  clear_exception(env);
  (*env)->PopLocalFrame(env, NULL);
}

static EGLDisplay display = EGL_NO_DISPLAY; /* what the program drew with when it last lost the screen */
static EGLContext context = EGL_NO_CONTEXT;

/* SDL does not queue the events of a program that loses the screen or gets it again: only a
 * watcher hears of them. This one queues them, under numbers of its own. */
static bool watch(void *data, SDL_Event *event) {
  Uint32 type = event->type == SDL_EVENT_WILL_ENTER_BACKGROUND ? SDL_EVENT_USER + 1
              : event->type == SDL_EVENT_DID_ENTER_FOREGROUND ? SDL_EVENT_USER + 2 : 0;
  if (event->type == SDL_EVENT_WILL_ENTER_BACKGROUND) {
    display = eglGetCurrentDisplay();
    context = eglGetCurrentContext();
  }
  if (type) {
    SDL_Event ours;
    SDL_zero(ours);
    ours.type = type;
    SDL_PushEvent(&ours);
  }
  return true;
}

void raclette_watch(void) { SDL_AddEventWatch(watch, NULL); }

/* Right after the watcher has heard that the screen is lost, SDL puts the OpenGL context away, and Android
 * destroys the surface of the window. The frame that then hears of it in Lisp has canvases to read and to draw
 * on, so with KEEP this gives the context a surface of one pixel, which nobody sees, and without it puts the
 * context away again, for SDL to find it as it left it. 0 where there are no such surfaces. */
int raclette_keep_context(int keep) {
  static EGLSurface surface = EGL_NO_SURFACE;
  if (display == EGL_NO_DISPLAY || context == EGL_NO_CONTEXT) return 0;
  if (!keep) return eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
  if (surface == EGL_NO_SURFACE) {
    EGLint id = 0, count = 0;
    EGLConfig config;
    if (!eglQueryContext(display, context, EGL_CONFIG_ID, &id)) return 0;
    const EGLint wanted[] = { EGL_CONFIG_ID, id, EGL_NONE }, size[] = { EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE };
    if (!eglChooseConfig(display, wanted, &config, 1, &count) || count < 1) return 0;
    surface = eglCreatePbufferSurface(display, config, size);
    if (surface == EGL_NO_SURFACE) return 0;
  }
  return eglMakeCurrent(display, surface, surface, context);
}

#ifdef RACLETTE_SBCL

#ifdef __aarch64__
#define CORE "sbcl/arm64-v8a.core"
#else
#define CORE "sbcl/x86_64.core"
#endif

extern int initialize_lisp(int argc, char **argv, char **envp);
extern char **environ;
long raclette_core_offset; /* for the runtime of SBCL: see nix/sbcl-android.nix */
int (*raclette_start)(const char *name); /* SBCL sets it when it has loaded the core */

/* The core is in the APK as it is, so SBCL can read it there. */
static int open_core(void) {
  JNIEnv *env = SDL_GetAndroidJNIEnv();
  jobject activity = SDL_GetAndroidActivity();
  jclass class = (*env)->GetObjectClass(env, activity);
  jmethodID method = (*env)->GetMethodID(env, class, "getAssets", "()Landroid/content/res/AssetManager;");
  jobject assets = (*env)->CallObjectMethod(env, activity, method);
  AAsset *asset = AAssetManager_open(AAssetManager_fromJava(env, assets), CORE, AASSET_MODE_UNKNOWN);
  off64_t start = 0, length = 0;
  int file = asset ? AAsset_openFileDescriptor64(asset, &start, &length) : -1;
  if (asset) AAsset_close(asset);
  (*env)->DeleteLocalRef(env, assets);
  (*env)->DeleteLocalRef(env, class);
  (*env)->DeleteLocalRef(env, activity);
  raclette_core_offset = start;
  return file;
}

/* What is printed goes nowhere on Android, so this takes it to the log, a line at a time. It has
 * another name there, for libraries of Android print too. */
static void *carry_to_log(void *in) {
  char *line = NULL;
  size_t room = 0;
  for (ssize_t n; (n = getline(&line, &room, in)) > 0; ) {
    if (line[n - 1] == '\n') line[n - 1] = 0;
    if (*line) __android_log_write(ANDROID_LOG_INFO, "raclette.out", line);
  }
  return NULL;
}

static void print_to_log(void) {
  int ends[2];
  pthread_t thread;
  if (pipe(ends)) return;
  dup2(ends[1], 1);
  dup2(ends[1], 2);
  close(ends[1]);
  if (!pthread_create(&thread, NULL, carry_to_log, fdopen(ends[0], "r"))) pthread_detach(thread);
}

/* SBCL begins on a stack of its own, and comes back here when it is ready. The program is then called
 * on the stack of this thread, for Java, which it calls through SDL, must know the stack it is on.
 *
 * SBCL keeps its signals, since errors and the collection of garbage need them. Android lets Java see
 * SIGSEGV first, and hands on what is not Java's. */
static int run_lisp(char *name) {
  print_to_log();
  int file = open_core();
  if (file < 0) { raclette_log("error: there is no core for this processor"); return 1; }
  char path[40];
  snprintf(path, sizeof path, "/proc/self/fd/%d", file);
  char *lisp_argv[] = { "raclette", "--core", path, "--noinform", NULL };
  initialize_lisp(4, lisp_argv, environ);
  close(file);
  return raclette_start(name);
}

#else

extern void init_raclette_lisp(cl_object);

static int run_lisp(char *name) {
  /* Java handles the signals of this process, and ECL must not take them from it. */
  static const int ours[] = { ECL_OPT_TRAP_SIGSEGV, ECL_OPT_TRAP_SIGFPE, ECL_OPT_TRAP_SIGINT, ECL_OPT_TRAP_SIGILL,
                              ECL_OPT_TRAP_SIGBUS, ECL_OPT_TRAP_SIGPIPE, ECL_OPT_SIGNAL_HANDLING_THREAD };
  for (size_t i = 0; i < sizeof ours / sizeof *ours; i++) ecl_set_option(ours[i], 0);

  char *lisp_argv[] = { "raclette", NULL };
  cl_boot(1, lisp_argv);
  ecl_init_module(NULL, init_raclette_lisp);
  cl_object ended = cl_funcall(2, cl_symbol_function(ecl_make_symbol("START-PROGRAM", "RACLETTE")),
                               ecl_make_simple_base_string(name, -1));
  return ended == ECL_NIL;
}

#endif

/* main function, directory of the program, directory for its data, and the port for SLY if it may be debugged */
int main(int argc, char **argv) {
  if (argc < 4) { raclette_log("error: too few arguments"); return 1; }
  if (argc > 4) setenv("RACLETTE_SLYNK_PORT", argv[4], 1);
  chdir(argv[2]);
  setenv("HOME", argv[3], 1);
  setenv("RACLETTE_DATA", argv[3], 1);
  setenv("XDG_DATA_HOME", argv[3], 1);
  return run_lisp(argv[1]);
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
