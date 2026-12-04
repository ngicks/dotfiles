#!/usr/bin/env bash

set -eCu

source "$(dirname "$0")/../optlib.sh"

GITREPO_ROOT=${GITREPO_ROOT:-$HOME/gitrepo}
CARGO_HOME=${CARGO_HOME:-$HOME/.cargo}
DENO_DIR=${DENO_DIR:-$HOME/.cache/deno}
DENO_INSTALL_ROOT=${DENO_INSTALL_ROOT:-$HOME/.deno/bin}
UV_HOME=${XDG_DATA_HOME:-$HOME/.local/share}/uv
ELAN_HOME=${ELAN_HOME:-$HOME/.elan}

# Resolve the shared cache from the host's uv (UV_CACHE_DIR is configured in
# the loginscript env). It lives under gitrepo, which 20-gitrepo.sh mounts at
# its host path, so no extra mount is needed and hardlinks into project venvs
# keep working. Fall back to the well-known path when uv is not on PATH.
if uv_cache_dir=$(uv cache dir 2>/dev/null) && [ -n "${uv_cache_dir}" ]; then
  UV_CACHE_DIR=${uv_cache_dir}
else
  UV_CACHE_DIR=${GITREPO_ROOT}/__global_storage/uv/cache
fi

# A bind mount with a missing src fails the whole `podman run`; these only
# appear once their runtime has been used, so create them.
mkdir -p "${CARGO_HOME}" "${DENO_DIR}" "${DENO_INSTALL_ROOT}" "${UV_HOME}" "${ELAN_HOME}"

opt --env "DENO_DIR=${DENO_DIR}"
opt --mount "type=bind,src=${DENO_DIR},dst=${DENO_DIR}"
opt --env "DENO_INSTALL_ROOT=${DENO_INSTALL_ROOT}"
opt --mount "type=bind,src=${DENO_INSTALL_ROOT},dst=${DENO_INSTALL_ROOT}"

# UV_HOME is a name local to this script; uv itself does not read it. uv
# derives its python and tool dirs from XDG_DATA_HOME/HOME, which is /root in
# the container, so without the explicit vars it never looks at the mount and
# venvs created inside (project .venv, mise pipx tools) record
# /root/.local/share/uv/python/..., a path the host does not have.
opt --env "UV_HOME=${UV_HOME}"
opt_ro --mount "type=bind,src=${UV_HOME},dst=${UV_HOME}"
opt --env "UV_PYTHON_INSTALL_DIR=${UV_HOME}/python"
opt --env "UV_TOOL_DIR=${UV_HOME}/tools"
opt --env "UV_CACHE_DIR=${UV_CACHE_DIR}"

opt --env "CARGO_HOME=${CARGO_HOME}"
opt_ro --mount "type=bind,src=${CARGO_HOME},dst=${CARGO_HOME}"

# elan keeps downloaded Lean toolchains here, about 3 GiB each. The image is
# from-scratch and /root is not persistent, so without the mount every new
# container would download them again.
# nixpkgs' elan patches each toolchain's ELF interpreter to its own glibc store
# path at install time. A toolchain therefore runs only where that path exists:
# reinstall it when the host and the image are built from different nixpkgs
# revisions, or after a GC drops that glibc.
opt --env "ELAN_HOME=${ELAN_HOME}"
opt_ro --mount "type=bind,src=${ELAN_HOME},dst=${ELAN_HOME}"
