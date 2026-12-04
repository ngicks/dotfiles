#!/usr/bin/env bash

set -Cue

case "$0" in
  */*) exec "${0%/*}/devenv/scripts/run.sh" "$@" ;;
  *) exec ./devenv/scripts/run.sh "$@" ;;
esac
