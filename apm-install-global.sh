#!/usr/bin/env bash

set -Cue

script_dir=$(cd "$(dirname "$0")" && pwd -P)

repo_url=https://github.com/ngicks/agents-package.git
checkout="${script_dir}/agents-package"

# The checkout is a gitignored plain clone, not a submodule: every installation
# uses the tip of main, so a commit pinned in this repository would only ever
# show up as a dirty submodule.
if [[ -d "${checkout}/.git" ]]; then
  # --ff-only refuses to merge, so local commits in the checkout stop the
  # installation instead of being silently installed.
  git -C "${checkout}" pull --ff-only
else
  git clone "${repo_url}" "${checkout}"
fi

installer="${checkout}/install-myenv.sh"

if [[ ! -f "${installer}" ]]; then
  echo "$(basename "$0"): ${installer} not found" >&2
  exit 1
fi

# The script is bind-mounted on its own, so the container runs exactly the file
# checked above whatever else devenv mounts. The destination sits outside /tmp
# because 10-core.sh replaces /tmp with a fresh tmpfs.
dst=/install-myenv.sh

# A login shell loads loginscript, which puts the mise shims (and so apm) on PATH.
exec "${script_dir}/devenv_run.sh" \
  "--mount type=bind,src=${installer},dst=${dst},ro --env MYENV_UPDATE" \
  -lc "exec bash ${dst}"
