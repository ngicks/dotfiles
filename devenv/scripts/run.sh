#!/usr/bin/env bash

set -Cue

# Parameter expansion and $PWD instead of dirname and pwd: this script runs on
# every launch and should not fork anything it can avoid.
case "$0" in
  */*) runner=${0%/*}/run-devenv.sh ;;
  *) runner=./run-devenv.sh ;;
esac

# run-devenv.sh bind-mounts the whole gitrepo tree, so a project inside it is
# already available in the container; only mount the cwd when it lives outside
# that tree.
gitrepo_root=${GITREPO_ROOT:-$HOME/gitrepo}
case "${PWD}/" in
  "${gitrepo_root}/"*) mount_opt="" ;;
  *) mount_opt="--mount type=bind,src=${PWD},dst=${PWD}" ;;
esac

first_arg=${1:-""}
if [ "$#" -ge 1 ]; then
  shift
fi

# Expanding environment variables here lets a caller that runs without a shell
# put values known only at run time in the options. envsubst instead of eval
# expands variables and nothing else.
if [[ "${first_arg}" == *'$'* ]]; then
  first_arg=$(printf "%s" "${first_arg}" | envsubst)
fi

DEVENV_READONLY=1 exec "${runner}" "${mount_opt} --workdir ${PWD} ${first_arg}" "$@"
