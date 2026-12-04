# Sourced by run-devenv.sh and invalidate-cache.sh. Sets devenv_cache_dir, the
# directory that holds the cached `podman run` arguments.
#
# XDG_RUNTIME_DIR is preferred because a reboot clears it. A cache hit skips
# the mkdirs of the opts.d scripts, and some bind sources live under
# XDG_RUNTIME_DIR themselves, so the first run after a boot has to rebuild.
# The same rebuild picks up changes in host memory and devices.
if [[ -n "${XDG_RUNTIME_DIR:-}" ]]; then
  devenv_cache_dir=${XDG_RUNTIME_DIR%/}/dotfiles/devenv/run-args
elif [[ -d "/run/user/${UID}" && -w "/run/user/${UID}" ]]; then
  # A caller without a login session (no XDG_RUNTIME_DIR) on Linux still gets
  # the per-boot directory; 12-crabswarm.sh falls back to the same path.
  devenv_cache_dir=/run/user/${UID}/dotfiles/devenv/run-args
else
  devenv_cache_dir=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/devenv/run-args
fi
