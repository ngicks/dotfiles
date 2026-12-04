#!/usr/bin/env bash

set -eCu

source "$(dirname "$0")/../optlib.sh"

MISE_CONFIG_DIR=$HOME/.dotfiles/config/mise
MISE_DATA_DIR=${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}

# A bind mount with a missing src fails the whole `podman run`; create it.
mkdir -p "${MISE_DATA_DIR}"

opt --env "MISE_GLOBAL_CONFIG_FILE=/root/.config/mise/mise.toml"

# Bare --env: podman reads the host value on every run, and the cached option
# list does not pin the value of the run that built it.
opt --env ADDITIONAL_MISE_TRUSTED_CONFIG_PATHS
opt --mount "type=bind,src=${MISE_CONFIG_DIR},dst=/root/.config/mise,ro"
# The data dir is shared with the host, but shims encode the absolute path of
# the mise binary that wrote them; keep the container's shims out of the mount.
opt --env "MISE_SHIMS_DIR=/root/.local/share/mise/shims"
opt --env "MISE_DATA_DIR=${MISE_DATA_DIR}"
opt_ro --mount "type=bind,src=${MISE_DATA_DIR},dst=${MISE_DATA_DIR}"
