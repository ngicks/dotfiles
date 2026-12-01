export PODMAN_IGNORE_CGROUPSV1_WARNING=1

# keep in sync with ../../environment.d/75-podman.conf
# quadlet-env holds machine-local units and drop-ins. home-manager does not
# manage it, so it stays writable.
_quadlet_env="${XDG_CONFIG_HOME:-$HOME/.config}/quadlet-env"
[ -d "${_quadlet_env}" ] || mkdir -p "${_quadlet_env}"
export_unless_container_override QUADLET_UNIT_DIRS "${XDG_CONFIG_HOME:-$HOME/.config}/containers/systemd:${XDG_CONFIG_HOME:-$HOME/.config}/quadlet:${_quadlet_env}"
unset _quadlet_env

if [[ -f $HOME/.config/containers/path.sh ]]; then
  . $HOME/.config/containers/path.sh
fi
