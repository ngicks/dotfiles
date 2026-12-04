#!/usr/bin/env bash

set -eCu

source "$(dirname "$0")/../optlib.sh"

# Bare --env: podman reads the host value on every run, and the cached option
# list does not pin the value of the run that built it.
opt --env TZ

if [ -f /etc/localtime ]; then
  opt --mount "type=bind,src=/etc/localtime,dst=/etc/localtime,ro"
fi
