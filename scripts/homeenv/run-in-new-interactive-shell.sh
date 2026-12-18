#!/usr/bin/env bash

set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "usage: ./run-in-new-interactive-shell.sh cwd command(one-liner)..."
  exit 1
fi

_cid=$(pman run --rm -t --workdir "$1" -- zsh)
# let hook refresh
pman send-keys "$_cid" "C-c"
pman send-keys "$_cid" "C-c"
pman send-keys "$_cid" "${*:2} && exit 0 || exit \$?"
pman send-keys "$_cid" "Enter"
if [[ -t 0 ]]; then
  pman attach "$_cid"
else
  pman wait "$_cid"
fi

