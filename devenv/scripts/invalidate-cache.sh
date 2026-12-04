#!/usr/bin/env bash

# Removes every cached `podman run` argument list, so the next run-devenv.sh
# evaluates opts.d again. Run it after a change run-devenv.sh cannot notice by
# itself: see the comment on the cache in run-devenv.sh.

set -eCu

source "$(dirname "$0")/cache-dir.sh"

rm -rf -- "${devenv_cache_dir}"
