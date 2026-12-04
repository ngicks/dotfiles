#!/usr/bin/env bash

set -eCu

source "$(dirname "$0")/../optlib.sh"

# The loginscript env sets these in interactive shells, but this may run from
# a bare shell (set -u would abort); fall back to go's own defaults.
GOPATH=${GOPATH:-$HOME/go}
GOBIN=${GOBIN:-${GOPATH}/bin}

# A bind mount with a missing src fails the whole `podman run`; create it.
mkdir -p "${GOPATH}"

opt --env "GOBIN=${GOBIN}"
opt --env "GOPATH=${GOPATH}"
opt --mount "type=bind,src=${GOPATH},dst=${GOPATH}"
