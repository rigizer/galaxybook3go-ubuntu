/* b3g-scroll: scale touchpad (finger) scroll in gnome-shell only.
 * Loaded via LD_PRELOAD from a systemd --user drop-in on org.gnome.Shell@.service.
 * Factor: env B3G_SCROLL_FACTOR (default 0.4). Wheel/continuous scroll untouched. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
struct libinput_event; struct libinput_event_pointer;
enum { B3G_SCROLL_FINGER = 405 }; /* LIBINPUT_EVENT_POINTER_SCROLL_FINGER */
extern struct libinput_event *libinput_event_pointer_get_base_event(struct libinput_event_pointer *);
extern int libinput_event_get_type(struct libinput_event *);
static double factor = -1;
/* do not leak the preload into apps gnome-shell launches */
__attribute__((constructor)) static void b3g_init(void) {
  const char *s = getenv("B3G_SCROLL_FACTOR"); factor = s ? atof(s) : 0.4;
  if (!(factor > 0 && factor <= 4)) factor = 0.4;
  unsetenv("LD_PRELOAD"); unsetenv("B3G_SCROLL_FACTOR");
}
static double f(struct libinput_event_pointer *e) {
  if (factor < 0) { const char *s = getenv("B3G_SCROLL_FACTOR"); factor = s ? atof(s) : 0.4;
    if (!(factor > 0 && factor <= 4)) factor = 0.4; }
  return libinput_event_get_type(libinput_event_pointer_get_base_event(e)) == B3G_SCROLL_FINGER ? factor : 1.0;
}
double libinput_event_pointer_get_scroll_value(struct libinput_event_pointer *e, int axis) {
  static double (*real)(struct libinput_event_pointer *, int);
  if (!real) real = dlsym(RTLD_NEXT, "libinput_event_pointer_get_scroll_value");
  return real(e, axis) * f(e);
}
double libinput_event_pointer_get_scroll_value_v120(struct libinput_event_pointer *e, int axis) {
  static double (*real)(struct libinput_event_pointer *, int);
  if (!real) real = dlsym(RTLD_NEXT, "libinput_event_pointer_get_scroll_value_v120");
  return real(e, axis) * f(e);
}
