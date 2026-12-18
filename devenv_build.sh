#!/usr/bin/env bash

set -Cue

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

name=devenv-image-build

# pman keeps the record of a finished command, and `pman run` refuses a
# name that is taken. A failed inspect means no record exists.
state=$(pman inspect "${name}" --format '{{.State}}' 2>/dev/null) || state=""

case "${state}" in
  "") ;;
  starting | running)
    echo "${name} is already running. Attach with \`pman attach ${name}\` or read \`pman logs ${name}\`."
    exit 0
    ;;
  *)
    echo "removing the previous ${name} (${state})"
    pman rm "${name}" >/dev/null
    ;;
esac

pman run --workdir "${here}" --name "${name}" -- dotfilesmgr standalone devenv build
