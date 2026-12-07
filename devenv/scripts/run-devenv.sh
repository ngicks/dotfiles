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
  exec podman ${podman_global_opts[@]+"${podman_global_opts[@]}"} \
    container run -it --rm --init \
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

# Sets podman_global_opts and forwardproxy_run_opts. While forwardproxy.service
# starts or runs, the container joins the forwardproxy network and an OCI hook
# runs `forwardproxy-enforce hook`, which sends tcp/80 and tcp/443 through the
# proxy and drops all other egress. See container/forwardproxy/README.md.
set_forwardproxy_opts() {
  podman_global_opts=()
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

  # The copy in this repository, not the one home-manager installs into
  # ~/.local/bin: that one stays at the last homeenv-install and may not know
  # `hook` yet. An OCI hook needs an absolute path.
  local enforce
  case "${script_dir}" in
    /*) enforce=${script_dir} ;;
    *) enforce=${PWD}/${script_dir} ;;
  esac
  enforce=${enforce}/../../bin/forwardproxy-enforce
  if [[ ! -x "${enforce}" ]]; then
    # Starting without the hook would leave the container on a network with
    # no route out, so the run stops here.
    echo "[ERROR]: forwardproxy.service is up but ${enforce} is not executable" >&2
    exit 1
  fi

  # --hooks-dir replaces podman's default hook directories, so the ones that
  # exist are passed again. podman rejects a directory that does not exist.
  local dir
  for dir in /usr/share/containers/oci/hooks.d /etc/containers/oci/hooks.d; do
    if [[ -d "${dir}" ]]; then
      podman_global_opts+=(--hooks-dir "${dir}")
    fi
  done
  local hooks_dir=${devenv_cache_dir%/*}/oci-hooks
  podman_global_opts+=(--hooks-dir "${hooks_dir}")
  if [[ "${DEVENV_DRY_RUN:-}" != "1" ]]; then
    write_forwardproxy_hook "${hooks_dir}" "${enforce}"
  fi

  forwardproxy_run_opts=(
    --network forwardproxy
    # podman otherwise copies the host's proxy variables into the container.
    # They point at 127.0.0.1, which is the container itself there.
    --http-proxy=false
  )
}

# The hook file is generated because an OCI hook needs an absolute path and
# the home directory differs between machines.
write_forwardproxy_hook() {
  local hooks_dir=$1 enforce=$2
  local file=${hooks_dir}/forwardproxy-enforce.json

  local path_json=${enforce//\\/\\\\}
  path_json=${path_json//\"/\\\"}
  # forwardproxy-enforce looks for nft and ip in the nix profile under HOME.
  local home_json=${HOME//\\/\\\\}
  home_json=${home_json//\"/\\\"}
  # createRuntime: the hook runs after podman has set up the network and
  # before the workload starts, and its failure aborts the start. The runtime
  # passes the hook no environment but the one listed here.
  local text
  printf -v text '%s\n' \
    '{' \
    '  "version": "1.0.0",' \
    '  "hook": {' \
    "    \"path\": \"${path_json}\"," \
    '    "args": ["forwardproxy-enforce", "hook"],' \
    '    "env": [' \
    '      "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",' \
    "      \"HOME=${home_json}\"" \
    '    ]' \
    '  },' \
    '  "when": { "always": true },' \
    '  "stages": ["createRuntime"]' \
    '}'

  # $(<file) reads without a fork; the file is rewritten only when it changes.
  if [[ -f "${file}" && "$(<"${file}")"$'\n' == "${text}" ]]; then
    return
  fi
  mkdir -p "${hooks_dir}"
  # rename keeps a concurrent podman from reading a half-written hook. The
  # temporary file lives outside the directory, where podman would read it.
  local tmp
  tmp=$(mktemp "${hooks_dir%/*}/tmp.XXXXXX")
  printf '%s' "${text}" >|"${tmp}"
  mv -f "${tmp}" "${file}"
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

  printf '%s' 'podman'
  local word quoted
  for word in ${podman_global_opts[@]+"${podman_global_opts[@]}"}; do
    quote_word "${word}"
    printf ' %s' "${quoted}"
  done
  printf '%s' ' container run -it --rm --init'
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
