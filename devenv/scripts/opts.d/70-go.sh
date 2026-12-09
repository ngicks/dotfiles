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

# go build and go test keep their work dir (go-build*) under os.TempDir()
# unless GOTMPDIR is set. /tmp is a 1g tmpfs charged to the container's memory
# limit (10-core.sh), and one link step of a large module fills it.
# A host directory is used instead of a volume: every container shares it, it
# is disk backed, and the host can inspect and prune it.
# TMPDIR stays on /tmp: only the go command's own work dir moves, so
# t.TempDir() and os.MkdirTemp still land in the per-container tmpfs.
go_tmp_dir=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/devenv/go-tmp
mkdir -p "${go_tmp_dir}"

# go removes its work dir on exit, but a SIGKILL (the OOM killer, a container
# stop) leaves it behind. Only day-old entries are removed, because another
# container may be building right now. This runs when the option cache is
# rebuilt, which happens at least once per boot.
find "${go_tmp_dir}" -mindepth 1 -maxdepth 1 -mtime +0 -exec rm -rf -- {} + 2>/dev/null || true

opt --env "GOTMPDIR=${go_tmp_dir}"
opt --mount "type=bind,src=${go_tmp_dir},dst=${go_tmp_dir}"
