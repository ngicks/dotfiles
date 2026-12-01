#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "moonbit.h"

static void forwardproxy_ignore_signal(int sig) { (void)sig; }

// Replaces the process image with `path`. `args` holds `argc` NUL-terminated
// strings back to back. Returns errno only when execv fails.
//
// The moonbitlang/async runtime blocks SIGCHLD in the calling thread and sets
// SIGPIPE to SIG_IGN. Both survive execv and would break squid's helper
// handling, so the mask is cleared and every signal gets a handler first:
// execv resets handled signals to SIG_DFL, while SIG_IGN would be inherited.
// Installing a no-op handler before unblocking keeps a pending signal from
// killing the process in between.
MOONBIT_FFI_EXPORT int32_t forwardproxy_execv(moonbit_bytes_t path,
                                              moonbit_bytes_t args,
                                              int32_t argc) {
  char **argv = calloc((size_t)argc + 1, sizeof(char *));
  if (argv == NULL) {
    return ENOMEM;
  }
  char *p = (char *)args;
  for (int32_t i = 0; i < argc; i++) {
    argv[i] = p;
    p += strlen(p) + 1;
  }
  argv[argc] = NULL;

  struct sigaction act;
  memset(&act, 0, sizeof(act));
  act.sa_handler = forwardproxy_ignore_signal;
  sigemptyset(&act.sa_mask);
  for (int sig = 1; sig < NSIG; sig++) {
    if (sig == SIGKILL || sig == SIGSTOP) {
      continue;
    }
    // Fails for signals reserved by libc; those keep their disposition.
    sigaction(sig, &act, NULL);
  }
  sigset_t empty;
  sigemptyset(&empty);
  pthread_sigmask(SIG_SETMASK, &empty, NULL);

  execv((const char *)path, argv);
  int err = errno;
  free(argv);
  return err;
}
