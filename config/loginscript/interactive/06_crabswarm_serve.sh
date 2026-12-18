if [[ -o login ]] && [[ "${IN_CONTAINER:-}" != "1" ]]; then
  if command -v pman > /dev/null 2>&1 && command -v crabswarm > /dev/null 2>&1; then
    # Backgrounded and disowned: nothing later in startup depends on the
    # daemon, so the prompt should not wait for `pman inspect`.
    {
      if [ "$(pman inspect crabswarm-serve --format '{{.State}}' 2> /dev/null)" != "running" ]; then
        pman start crabswarm-serve > /dev/null 2>&1 \
          || pman run --name crabswarm-serve --rm --restart always -- crabswarm serve \
          || echo "loginscript: failed to start crabswarm-serve under pman" >&2
      fi
    } < /dev/null &!
  fi
fi
