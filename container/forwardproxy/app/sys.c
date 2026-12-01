#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "moonbit.h"

// PID of squid once the supervisor has started it, 0 before.
static volatile sig_atomic_t forwardproxy_child = 0;

// The supervisor is PID 1 of the container. The kernel drops signals that
// PID 1 has no handler for, so SIGTERM from `podman stop` would otherwise be
// lost. Before squid runs there is nothing to stop gracefully, and the
// supervisor ends at once; ktutil, kinit and the other short-lived children
// die with the container's PID namespace.
static void forwardproxy_forward(int sig) {
  pid_t child = forwardproxy_child;
  if (child > 0) {
    kill(child, sig);
  } else {
    _exit(128 + sig);
  }
}

// Installs the forwarding handler for SIGTERM, SIGINT and SIGHUP and unblocks
// them in the calling thread. Returns errno on failure.
MOONBIT_FFI_EXPORT int32_t forwardproxy_forward_signals(void) {
  struct sigaction act;
  memset(&act, 0, sizeof(act));
  act.sa_handler = forwardproxy_forward;
  sigemptyset(&act.sa_mask);
  act.sa_flags = SA_RESTART;
  int signals[] = {SIGTERM, SIGINT, SIGHUP};
  sigset_t set;
  sigemptyset(&set);
  for (size_t i = 0; i < sizeof(signals) / sizeof(signals[0]); i++) {
    if (sigaction(signals[i], &act, NULL) != 0) {
      return errno;
    }
    sigaddset(&set, signals[i]);
  }
  return pthread_sigmask(SIG_UNBLOCK, &set, NULL);
}

MOONBIT_FFI_EXPORT void forwardproxy_set_child(int32_t pid) {
  forwardproxy_child = pid;
}

// Returns errno, or 0 when the signal was sent.
MOONBIT_FFI_EXPORT int32_t forwardproxy_kill(int32_t pid, int32_t sig) {
  return kill(pid, sig) == 0 ? 0 : errno;
}

MOONBIT_FFI_EXPORT int32_t forwardproxy_sighup(void) { return SIGHUP; }

MOONBIT_FFI_EXPORT int32_t forwardproxy_sigterm(void) { return SIGTERM; }

// Overwrites the value of the environment variable `name` (NUL-terminated) in
// place and removes the variable. The initial environment lives on the
// process stack, and /proc/<pid>/environ serves exactly those bytes for the
// whole life of the process, so unsetenv alone would leave the value
// readable there.
MOONBIT_FFI_EXPORT void forwardproxy_scrub_env(moonbit_bytes_t name) {
  char *value = getenv((const char *)name);
  if (value != NULL) {
    explicit_bzero(value, strlen(value));
  }
  unsetenv((const char *)name);
}
