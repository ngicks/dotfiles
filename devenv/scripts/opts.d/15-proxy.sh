#!/usr/bin/env bash

set -eCu

source "$(dirname "$0")/../optlib.sh"

host_proxy=${HTTP_PROXY:-${http_proxy:-}}

case "${host_proxy}" in
  http://127.0.0.1:3128|https://127.0.0.1:3128)
    ;;
  *)
    exit 0
    ;;
esac

DEVENV_PROXY=${DEVENV_PROXY:-http://host.containers.internal:3128}

opt --env "HTTP_PROXY=${DEVENV_PROXY}"
opt --env "HTTPS_PROXY=${DEVENV_PROXY}"
opt --env "http_proxy=${DEVENV_PROXY}"
opt --env "https_proxy=${DEVENV_PROXY}"

# Bare --env: podman reads the host value on every run, and the cached option
# list does not pin the value of the run that built it.
opt --env NO_PROXY
opt --env no_proxy
