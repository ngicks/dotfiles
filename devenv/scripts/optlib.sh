# Sourced by the opts.d scripts.
#
# Each line an opts.d script prints is bash source for the words of one podman
# option. run-devenv.sh stores the lines in a cache file as the body of an
# array and evaluates them on every run. A value that must follow the calling
# environment on every run therefore stays in the line as an unexpanded
# "${var}" or "$(command)"; everything else is resolved once, when the cache
# is built.

# opt prints one option whose words are fixed at cache-build time.
opt() {
  printf '%s\n' "$(quote_words "$@")"
}

# opt_ro prints a --mount option that is read-only when DEVENV_READONLY=1.
# run-devenv.sh sets devenv_ro from DEVENV_READONLY before it evaluates the
# line: run.sh mounts read-only and mise-up.sh does not, and both share one
# cache file.
opt_ro() {
  printf '%s\n' "$(quote_words "$@")\"\${devenv_ro}\""
}

quote_words() {
  local line
  printf -v line '%q ' "$@"
  line=${line% }
  # %q escapes commas (bash 5.3), which only matter inside braces, and %q
  # escapes those braces too. Unescaped commas keep --mount values readable.
  printf '%s' "${line//\\,/,}"
}
