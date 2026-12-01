# Desktop sessions import the graphical session variables into the systemd user
# manager through config/autostart/import-graphical-env.desktop. WSLg runs no
# desktop session that processes autostart entries, so the first local shell
# with a display does the same import and starts graphical-env.target.
#
# The flag lives in XDG_RUNTIME_DIR, which systemd clears together with the
# user manager, so the import runs once per manager. SSH sessions are skipped
# so that a forwarded X display never replaces the local one.
if [ "${IN_CONTAINER:-0}" != "1" ] \
  && [ -z "${SSH_CONNECTION:-}" ] \
  && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] \
  && [ -n "${XDG_RUNTIME_DIR:-}" ] \
  && [ ! -e "${XDG_RUNTIME_DIR}/loginscript-graphical-env" ] \
  && [ -d /run/systemd/system ]; then
  # Same tool as env/02_gpg.sh. It skips unset names silently.
  if dbus-update-activation-environment --systemd \
      DISPLAY WAYLAND_DISPLAY XAUTHORITY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE SWAYSOCK SSL_CERT_FILE \
      2> /dev/null \
    && systemctl --user start --no-block graphical-env.target 2> /dev/null; then
    : > "${XDG_RUNTIME_DIR}/loginscript-graphical-env" 2> /dev/null

    # 90_forwardproxy.sh reads the forwardproxy.service state right after this
    # file. The start queued above may still sit as a job, so this shell would
    # miss the proxy. Only this first shell waits, for about 5 s at most, until
    # the unit leaves the job queue. The unit then sits in start, where podman
    # decrypts the secret and may wait for pinentry, or it has settled. The
    # unit skips itself without the domain drop-in, so the shell does not wait
    # at all on such a machine.
    if [ -e "${XDG_CONFIG_HOME:-$HOME/.config}/quadlet-env/forwardproxy.container.d/10-domain.conf" ]; then
      __ge_wait=0
    else
      __ge_wait=20
    fi
    while [ "$__ge_wait" -lt 20 ]; do
      case "$(systemctl --user show --property=SubState --property=Job forwardproxy.service 2> /dev/null)" in
        *SubState=start* | *SubState=running*) break ;;
        *Job=[0-9]*) ;;
        *) break ;;
      esac
      sleep 0.25
      __ge_wait=$((__ge_wait + 1))
    done
    unset __ge_wait
  fi
fi
