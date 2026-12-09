# Prints when the tailscale login (the node key) expires, or that it already
# has. An expired key drops the machine off the tailnet until
# `tailscale up --force-reauth` or a login in the admin console renews it.
zmodload zsh/datetime 2>/dev/null

tailscale_login_expiry_message() {
  # One line: BackendState, the key expiry as epoch seconds, and tailscaled's
  # own expired flag. The expiry is empty when key expiry is disabled for the
  # node or when the node never logged in.
  # tailscaled writes the expiry in UTC with a fraction; fromdateiso8601
  # accepts neither a fraction nor an offset, hence the sub and the try.
  local line
  line=$(tailscale status --json 2>/dev/null | jq -r '
    [
      .BackendState // "",
      ((.Self.KeyExpiry // "") | try (sub("\\.[0-9]+"; "") | fromdateiso8601) catch ""),
      (.Self.Expired // false)
    ] | join(" ")
  ' 2>/dev/null) || return 0
  [[ -n "$line" ]] || return 0

  local state expiry expired
  read -r state expiry expired <<<"$line"
  # Without an expiry the line has two fields.
  if [[ "$expiry" == (true|false) ]]; then
    expired=$expiry
    expiry=""
  fi

  if [[ -z "$expiry" ]]; then
    if [[ "$state" == "NeedsLogin" ]]; then
      echo "tailscale: not logged in"
    fi
    return 0
  fi

  local at
  strftime -s at "%Y-%m-%d %H:%M:%S" "$expiry"
  local left=$((expiry - EPOCHSECONDS))
  # tailscaled's flag is checked too: it follows the control server, which
  # can expire a key ahead of the recorded time.
  if [[ "$expired" == "true" ]] || ((left <= 0)); then
    echo "tailscale: login EXPIRED at ${at}; run \`tailscale up --force-reauth\`"
  elif ((left < 86400)); then
    echo "tailscale: login expires at ${at} (in $((left / 3600)) hours)"
  else
    echo "tailscale: login expires at ${at} (in $((left / 86400)) days)"
  fi
}

# IN_CONTAINER: the devenv container has no tailscaled socket.
if [[ -o login ]] && [[ "${IN_CONTAINER:-}" != "1" ]]; then
  if command -v tailscale >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    tailscale_login_expiry_message
  fi
fi
