# Points shells at the local forward proxy while forwardproxy.service starts or
# runs. The unit alone decides whether this machine uses the proxy: its
# ExecCondition= skips it without the domain drop-in. The shell only asks
# systemd for the unit state.
if [ "${IN_CONTAINER:-0}" != "1" ] && [ -d /run/systemd/system ]; then
  # SubState instead of is-active: ActiveState=activating also covers
  # ExecCondition=, which may still skip the unit, and auto-restart, the wait
  # between retries while the KDC is unreachable.
  case "$(systemctl --user show --property=SubState --value forwardproxy.service 2> /dev/null)" in
    start-pre | start | start-post | running*)
      export HTTP_PROXY=http://127.0.0.1:21328
      export HTTPS_PROXY="$HTTP_PROXY"
      export http_proxy="$HTTP_PROXY"
      export https_proxy="$HTTP_PROXY"
      # Nested shells inherit NO_PROXY and run this again, so append only the
      # hosts that are missing.
      for __fp_var in NO_PROXY no_proxy; do
        eval "__fp_val=\${${__fp_var}:-}"
        for __fp_host in localhost 127.0.0.1 ::1; do
          case ",${__fp_val}," in
            *",${__fp_host},"*) ;;
            *) __fp_val="${__fp_val:+${__fp_val},}${__fp_host}" ;;
          esac
        done
        export "${__fp_var}=${__fp_val}"
      done
      unset __fp_var __fp_val __fp_host
      ;;
  esac
fi
