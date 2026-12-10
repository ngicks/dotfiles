#!/usr/bin/env bash

set -Cue

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

name=devenv-image-build

# cmdman keeps the record of a finished command, and `cmdman run` refuses a
# name that is taken. A failed inspect means no record exists.
state=$(cmdman inspect "${name}" --format '{{.State}}' 2>/dev/null) || state=""

case "${state}" in
  "") ;;
  starting | running)
    echo "${name} is already running. Attach with \`cmdman attach ${name}\` or read \`cmdman logs ${name}\`."
    exit 0
    ;;
  *)
    echo "removing the previous ${name} (${state})"
    cmdman rm "${name}" >/dev/null
    ;;
esac

cmdman run --workdir "${here}" --name "${name}" -- dotfilesmgr standalone devenv build
