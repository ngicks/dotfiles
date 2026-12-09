#!/usr/bin/env bash

set -eCu

# Parameter expansion instead of dirname: a cache hit must not fork anything
# it can avoid.
case "$0" in
  */*) script_dir=${0%/*} ;;
  *) script_dir=. ;;
esac

source "${script_dir}/cache-dir.sh"

# The image and the option list are cached, because selecting the image and
# running opts.d cost about a second of forks (podman, git, crabswarm, pnpm,
# uv). One cache file exists per combination of the variables below.
#
# A cache hit skips everything those scripts do: probing the host, mkdir of
# bind sources, creating volumes. The cache is rebuilt when
#   - a script under this directory is newer than the cache file,
#   - a git tag was added (the tag names the image),
#   - the cache directory was cleared, which a reboot does on Linux.
# Anything else needs invalidate-cache.sh: a deleted bind source or volume, a
# host device or socket that appeared or vanished, a tool that newly resolves
# a path (pnpm, uv, crabswarm), an image removed from the store.
#
# List here every variable that select-latest-devenv.sh, opts.sh or an opts.d
# script reads to decide the image or the options. Variables that the option
# list leaves for run time are not listed: bare `--env VAR` options and
# DEVENV_READONLY (see optlib.sh).
#
# The forward proxy options are not cached at all: forwardproxy.service starts
# and stops between runs, and nothing above would notice.
cache_key_vars=(
  DEVENV_TAG
  DEVENV_KVM
  DEVENV_KVM_SHM_SIZE
  DEVENV_INCUS
  DEVENV_PODMAN
  DEVENV_PODMAN_DIST
  DEVENV_PODMAN_IMAGE_STORE
  DEVENV_GPU
  DEVENV_PROXY
  HTTP_PROXY
  http_proxy
  HOME
  XDG_CONFIG_HOME
  XDG_DATA_HOME
  XDG_CACHE_HOME
  XDG_RUNTIME_DIR
  GITREPO_ROOT
  CRABSWARM_CONF
  CRABSWARM_GIT_REPO_BASE_DIR
  SSL_CERT_FILE
  INCUS_SOCKET
  INCUS_DIR
  INCUS_CONF
  MISE_DATA_DIR
  APM_CACHE_DIR
  HF_HOME
  CARGO_HOME
  DENO_DIR
  DENO_INSTALL_ROOT
  ELAN_HOME
  UV_CACHE_DIR
  MOON_HOME
  pnpm_config_store_dir
  GOPATH
  GOBIN
)

main() {
  local arg1=${1:-}
  if (($# >= 1)); then
    shift
  fi

  # Read by the option lines that opt_ro (optlib.sh) emits.
  devenv_ro=""
  if [[ "${DEVENV_READONLY:-}" == "1" ]]; then
    devenv_ro=",ro"
  fi

  local cache_file
  cache_file=$(cache_file_path)

  if cache_is_fresh "${cache_file}"; then
    # Defines devenv_image and devenv_opts.
    source "${cache_file}"
  else
    build_cache_text
    eval "${cache_text}"
    if [[ "${DEVENV_DRY_RUN:-}" != "1" ]]; then
      "${script_dir}/ensure-podman-volume.sh"
      if [[ "${cacheable}" == "1" ]]; then
        write_cache "${cache_file}"
      fi
    fi
  fi

  set_forwardproxy_opts
  # ${arr[@]+...} instead of a bare expansion: empty array + set -u errors on
  # bash 3.x (macOS).
  devenv_opts+=(${forwardproxy_run_opts[@]+"${forwardproxy_run_opts[@]}"})

  if [[ "${DEVENV_DRY_RUN:-}" == "1" ]]; then
    print_command "${arg1}" "$@"
    return
  fi

  # arg1 stays outside the evaluated cache text and is only word-split:
  # callers pass it without a shell and must not get their text evaluated.
  exec podman container run -it --rm --init \
    "${devenv_opts[@]}" \
    ${arg1} \
    "${devenv_image}" \
    "$@"
}

cache_file_path() {
  local name key=""
  for name in "${cache_key_vars[@]}"; do
    # ${!name+=} keeps an unset variable apart from an empty one.
    key+="${name}${!name+=}${!name-}"$'\n'
  done
  # opts.sh and the opts.d scripts ask these tools for paths and fall back to
  # well-known ones when a tool is missing (e.g. during `mise up`). Presence
  # is part of the key so a fallback answer is not served to a caller that
  # has the tool.
  for name in crabswarm pnpm uv; do
    if type -P "${name}" >/dev/null; then
      key+="${name}"$'\n'
    fi
  done
  local sum
  sum=$(cksum <<<"${key}")
  printf '%s\n' "${devenv_cache_dir}/${sum%% *}.sh"
}

cache_is_fresh() {
  local cache=$1
  [[ -f "${cache}" ]] || return 1
  local repo_git=${script_dir}/../../.git
  local input
  # The opts.d directory itself is listed to notice a removed script.
  for input in \
    "${script_dir}"/*.sh \
    "${script_dir}/opts.d" \
    "${script_dir}/opts.d"/*.sh \
    "${repo_git}/refs/tags" \
    "${repo_git}/packed-refs"; do
    if [[ "${input}" -nt "${cache}" ]]; then
      return 1
    fi
  done
}

# Sets forwardproxy_run_opts. While forwardproxy.service starts or runs, the
# container joins the forwardproxy network and uses the squid container as an
# explicit proxy. See container/forwardproxy/README.md.
set_forwardproxy_opts() {
  forwardproxy_run_opts=()

  # The machine-local drop-in is the on/off switch of the unit. Testing for
  # it first spares machines without the proxy the systemctl fork.
  [[ -d /run/systemd/system ]] || return 0
  [[ -e "${XDG_CONFIG_HOME:-$HOME/.config}/quadlet-env/forwardproxy.container.d/10-domain.conf" ]] || return 0
  # The same states as config/loginscript/env-post/90_forwardproxy.sh, which
  # explains the choice of SubState.
  case "$(systemctl --user show --property=SubState --value forwardproxy.service 2>/dev/null)" in
    start-pre | start | start-post | running*) ;;
    *) return 0 ;;
  esac

  # The container name, not host.containers.internal: the host publishes the
  # port on 127.0.0.1 only, and the forwardproxy network has no default route.
  local proxy=http://forwardproxy:21328

  # Names that must bypass the proxy: squid cannot resolve the aliases of the
  # caller's own podman networks, and it is not a member of them.
  # DEVENV_NO_PROXY carries those aliases, comma-separated (see
  # config/cmdman/compose/devenv.yaml), because only the caller knows them.
  local no_proxy_list=${NO_PROXY:-${no_proxy:-}}
  local host
  local IFS=,
  for host in localhost 127.0.0.1 ::1 forwardproxy ${DEVENV_NO_PROXY:-}; do
    case ",${no_proxy_list}," in
      *",${host},"*) ;;
      *) no_proxy_list+=${no_proxy_list:+,}${host} ;;
    esac
  done

  forwardproxy_run_opts=(
    --network forwardproxy
    # podman otherwise copies the host's proxy variables into the container.
    # They point at 127.0.0.1, which is the container itself there. It also
    # stops copying NO_PROXY, so both spellings are set below.
    --http-proxy=false
    --env "HTTP_PROXY=${proxy}"
    --env "HTTPS_PROXY=${proxy}"
    --env "http_proxy=${proxy}"
    --env "https_proxy=${proxy}"
    --env "NO_PROXY=${no_proxy_list}"
    --env "no_proxy=${no_proxy_list}"
  )
}

# Sets cache_text, the bash source that defines devenv_image and devenv_opts,
# and cacheable.
build_cache_text() {
  cacheable=1

  local image select_status=0
  image=$("${script_dir}/select-latest-devenv.sh") || select_status=$?
  case "${select_status}" in
    0) ;;
    # A fallback image is a stopgap until the image for the current tag is
    # loaded. Caching it would keep the stopgap after that image arrives.
    3) cacheable=0 ;;
    *) exit "${select_status}" ;;
  esac

  local opts
  opts=$("${script_dir}/opts.sh")

  printf -v cache_text '%s\ndevenv_image=%q\ndevenv_opts=(\n%s\n)\n' \
    "# Generated by devenv/scripts/run-devenv.sh. Remove with devenv/scripts/invalidate-cache.sh." \
    "${image}" \
    "${opts}"
}

write_cache() {
  local cache=$1
  mkdir -p "${devenv_cache_dir}"
  # Several runners start at once under cmdman; rename keeps a reader from
  # sourcing a half-written file.
  local tmp
  tmp=$(mktemp "${devenv_cache_dir}/tmp.XXXXXX")
  printf '%s' "${cache_text}" >|"${tmp}"
  mv -f "${tmp}" "${cache}"
}

# DEVENV_DRY_RUN=1 prints the assembled command instead of executing it. A dry
# run never writes the cache, because it creates no podman volume. On a cache
# miss the mkdirs of the opts.d scripts still happen.
print_command() {
  local arg1=$1
  shift

  printf '%s' 'podman container run -it --rm --init'
  local word quoted
  for word in "${devenv_opts[@]}"; do
    quote_word "${word}"
    if [[ "${word}" == --* ]]; then
      printf ' \\\n  %s' "${quoted}"
    else
      printf ' %s' "${quoted}"
    fi
  done
  if [[ -n "${arg1}" ]]; then
    printf ' \\\n  %s' "${arg1}"
  fi
  quote_word "${devenv_image}"
  printf ' \\\n  %s' "${quoted}"
  for word in "$@"; do
    quote_word "${word}"
    printf ' \\\n  %s' "${quoted}"
  done
  printf '\n'
}

# Sets quoted. %q escapes commas, which need no escape outside braces;
# unescaped commas keep --mount values readable.
quote_word() {
  printf -v quoted '%q' "$1"
  quoted=${quoted//\\,/,}
}

main "$@"
