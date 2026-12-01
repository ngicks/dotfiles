# forwardproxy

forwardproxy is a squid container that forwards all traffic to a corporate parent proxy.
Squid authenticates to the parent with Kerberos (Negotiate).
Host tools and containers use it as an explicit proxy on port 21328.
Squid also intercepts tcp/80 and tcp/443 of containers on the `forwardproxy` podman network.
Those containers need no proxy settings.
One podman secret holds the parent URL with the domain credentials.
The decrypted credentials and the keytab derived from them live only in RAM and on tmpfs.

## On and off per machine

The machine-local drop-in `~/.config/quadlet-env/forwardproxy.container.d/10-domain.conf` is the switch.
A machine with the drop-in starts the proxy with every graphical login, whatever network it is on.
A machine without the drop-in never starts the proxy.
The unit's `ConditionPathExists=` checks for that exact path under `$XDG_CONFIG_HOME`.
Without it, systemd skips the unit without running any of its commands.
A skipped unit is not marked failed, and it never decrypts the secret.
Removing the drop-in and running `systemctl --user daemon-reload` turns the proxy off for the machine.

## Quick start

1. Build the image `localhost/forwardproxy:1.0.0`.

   ```sh
   just build
   ```

2. Store the parent URL as the podman secret `forwardproxy-parent`.
   Percent-encode the user and the password (`@` is `%40`, `:` is `%3A`, `/` is `%2F`, `%` is `%25`).

   ```sh
   just secret-create key=<gpg key id>
   # Parent proxy URL (http://user:password@host:port): http://alice:s3cr%40t@proxy.corp.example.com:8080
   ```

   The secret uses podman's `pass` driver.
   The driver encrypts the secret with the given gpg key.
   The encrypted file goes to `$PASSWORD_STORE_DIR` or `~/.password-store`.
   `just secret-create key=<gpg key id>,root=<absolute dir>` selects another directory.
   The pass driver resolves a missing or relative `root` against the current directory of every podman call.
   The recipe therefore always passes an absolute `root`.

3. Write the machine-local domain drop-in `~/.config/quadlet-env/forwardproxy.container.d/10-domain.conf`.

   The values belong to `[Service]`.
   The unit passes them into the container with `--env`.

   ```ini
   [Service]
   Environment=FORWARDPROXY_REALM=CORP.EXAMPLE.COM
   # Environment=FORWARDPROXY_KDC=dc1.corp.example.com
   ```

4. Start the unit and check it.

   ```sh
   systemctl --user daemon-reload
   just start
   just status
   just test-explicit
   ```

`just` lists every recipe.
The container tests are `test-explicit-container`, `test-transparent` and `test-dns`.

## Using the proxy

- Host tools set `http_proxy` and `https_proxy` to `http://127.0.0.1:21328`.
- An explicit consumer joins the network `forwardproxy` and sets `http_proxy` and `https_proxy` to `http://forwardproxy:21328`.
  The network has no default route.
  The consumer reaches only the proxy and DNS.
- A transparent consumer joins the network `forwardproxy`.
  `forwardproxy-enforce apply <container-or-pod>` runs after every start.
  The command routes the consumer's traffic to squid and drops everything except tcp/80, tcp/443 and DNS.
- A consumer can combine both modes.

`example/example-consumer.container` shows a consumer unit with both modes.
The parent proxy may inspect TLS.
Consumers therefore mount the host CA bundle at `/etc/ssl/certs/ca-certificates.crt`.

## Configuration

| Item | Value |
| --- | --- |
| Image | `localhost/forwardproxy:<tag>`; the file `tag` holds the version |
| Secret | podman secret `forwardproxy-parent` (pass driver), content `http://user:password@host:port`; the unit decrypts it to `$XDG_RUNTIME_DIR/forwardproxy-parent` and bind-mounts that file at `/run/secrets/forwardproxy-parent` |
| `FORWARDPROXY_REALM` | Kerberos realm, equal to the AD domain. Required unless the URL user is `user%40REALM`. The value is upper-cased. |
| `FORWARDPROXY_KDC` | Optional `host[:port]` of a KDC. Kerberos otherwise discovers KDCs through DNS SRV records. |
| Ports | 21328 explicit proxy; 21329 intercepted HTTP; 21330 intercepted HTTPS |
| Networks | `forwardproxy` (10.213.28.0/24, gateway 10.213.28.1, no default route, squid at 10.213.28.2); `forwardproxy-egress` for squid's own default route |
| State | tmpfs at `/run/forwardproxy` (mode 0700) |

The units live in `config/quadlet/forwardproxy.container`, `config/quadlet/forwardproxy.network` and `config/quadlet/forwardproxy-egress.network`.

The entrypoint `/usr/local/bin/forwardproxy run` is the image's default command.
It prepares the Kerberos, TLS and nftables state.
It then replaces itself with squid in the foreground.
Squid reports readiness through `NOTIFY_SOCKET`.
The unit uses `Notify=true` and becomes active once squid listens.
`run` exits 3 when the KDC rejects the credentials.
It exits 4 when the URL in the secret or the settings of the drop-in are unusable.
It exits 1 on any other error.

### What the unit must provide

- The container starts as root with podman's default capabilities plus `CAP_NET_ADMIN`.
  `run` needs `CAP_CHOWN` and `CAP_DAC_OVERRIDE`, and squid needs `CAP_SETUID` and `CAP_SETGID` to drop to the user `proxy`.
  `DropCapability=ALL` breaks the container.
- `/run/forwardproxy` is a tmpfs mount of its own.
  `run` refuses to start on any other file system.
- The log driver hands the container pipes.
  The unit uses `k8s-file` with `max-size=10mb`, because the podman of `podman-static-dist` has no journald driver.
  The log file is `$XDG_RUNTIME_DIR/forwardproxy.log`, so it survives the removal of a container whose start failed.
  `podman logs forwardproxy` or `just logs` shows the log.
- The container sits on the network `forwardproxy` at 10.213.28.2 and on the network `forwardproxy-egress`.
- `PublishPort=127.0.0.1:21328:21328` serves host tools and `just test-explicit`.
- `RestartPreventExitStatus=3 4` keeps systemd from retrying rejected credentials and unusable settings.
  Every retry would count as another failed logon toward the domain account lockout.
- `/run/secrets/forwardproxy-parent` is a bind mount of a file on a tmpfs.
  `run` refuses to start on any other file system.
  `Secret=forwardproxy-parent,type=mount` fails this check by design.

## How the credentials flow

1. `ExecStartPre=` runs `podman secret inspect --showsecret` after `ConditionPathExists=` has found the drop-in.
   The pass driver decrypts the secret with gpg.
   The shell writes the URL to `$XDG_RUNTIME_DIR/forwardproxy-parent` with mode 0600.
   `Volume=` bind-mounts that file at `/run/secrets/forwardproxy-parent`.
   `ExecStartPost=` unlinks the file once squid is ready, and `ExecStopPost=` unlinks it after a failed start.
   The container keeps its mount of the unlinked file until it exits.
2. `forwardproxy run` checks that `/run/secrets/forwardproxy-parent` is a tmpfs mount.
   It reads the file and parses the URL.
   It percent-decodes the user and the password.
3. It writes `krb5.conf` to `/run/forwardproxy`.
   It stops when that directory is not a tmpfs.
4. MIT `ktutil` builds `/run/forwardproxy/krb5.keytab` with `addent -password -p user@REALM -k 1 -f`.
   The password goes to ktutil's stdin after ktutil prompts for it.
   The password never appears in argv or the environment.
5. `kinit -k -t` proves that the keytab yields a ticket.
6. squid.conf gets `cache_peer ... login=NEGOTIATE:user@REALM`.
   `KRB5_KTNAME` points squid at the keytab.
   Squid obtains and renews its tickets from the keytab by itself.

A wrong password or an unreachable KDC stops the container at step 5.
`just logs` shows the reason.
A rejected password, an unknown user, an expired password or a locked account ends the start with exit code 3.
systemd does not retry exit code 3.
An unusable URL or an invalid realm ends the start with exit code 4, which systemd does not retry either.
An unreachable KDC ends the start with exit code 1.
This happens when the machine boots before the network or the VPN is up.
`Restart=on-failure` retries exit code 1 without a limit.
The delay between retries grows from 10 seconds to 5 minutes.
Each retry decrypts the secret again.

Kerberos uses the parent host exactly as the URL spells it for the `HTTP/` service principal.
`krb5.conf` sets `dns_canonicalize_hostname = fallback`.
Kerberos tries the canonical name of the parent only when the name as given fails.

### What is stored where

| Data | Location | Survives a power loss |
| --- | --- | --- |
| Parent URL, encrypted | `$PASSWORD_STORE_DIR` or `~/.password-store` (`<id>.gpg`), plus the secret's metadata in podman's graphroot | yes |
| Parent URL, decrypted | `$XDG_RUNTIME_DIR/forwardproxy-parent` (tmpfs) during the start, then only the container's mount of the unlinked file; memory of `forwardproxy run` | no |
| Keytab, krb5.conf, squid.conf | `/run/forwardproxy` (tmpfs inside the container) | no |
| Kerberos tickets | squid's memory credential cache | no |

The unit does not use `Secret=`.
Podman 5.7 and 6.1 copy a `Secret=` value into the container's static directory under the graphroot.
`type=mount` lands in `userdata/secrets/<name>`, and `type=env` lands in the OCI bundle `userdata/config.json`.
Both copies stay on disk until podman removes the container, and both survive a power loss.
The unit sets `MemorySwapMax=0`, so the kernel does not swap the unit's memory or the tmpfs pages the unit wrote.
This needs cgroup v2 with the memory controller delegated to the user manager.
The gpg-agent runs outside the unit and relies on its own locked memory.

## Topology

```mermaid
flowchart LR
  hosttools["host tools"]
  subgraph fpnet["network forwardproxy 10.213.28.0/24, no default route"]
    explicit["explicit consumer<br/>https_proxy=forwardproxy:21328"]
    transparent["transparent consumer<br/>default via 10.213.28.2"]
    aardvark["aardvark-dns<br/>10.213.28.1"]
  end
  subgraph squidns["forwardproxy container 10.213.28.2"]
    nat["nftables prerouting<br/>80 to 21329, 443 to 21330"]
    explicitport["squid 21328"]
    interceptport["squid 21329 and 21330"]
  end
  hosttools -->|"127.0.0.1:21328"| explicitport
  explicit -->|"tcp 21328"| explicitport
  transparent -->|"tcp 80 and 443"| nat
  nat --> interceptport
  explicit -->|"DNS"| aardvark
  transparent -->|"DNS"| aardvark
  explicitport -->|"network forwardproxy-egress"| parent["corporate parent proxy"]
  interceptport -->|"network forwardproxy-egress"| parent
  parent --> internet["Internet"]
```

Squid sends every request to the parent with a Kerberos `Proxy-Authorization` header.
For intercepted HTTPS, squid reads the SNI from the TLS ClientHello.
Squid then opens a `CONNECT` tunnel through the parent.
Squid never decrypts TLS.

## Why the redirect runs in squid's network namespace

Squid learns the original destination of an intercepted connection from conntrack.
Conntrack state exists per network namespace.
The redirect therefore has to happen in the namespace where squid listens.
A redirect inside the consumer would point at the consumer's own loopback.

The split also keeps consumers from changing the rules.
The redirect rules belong to the squid container.
`forwardproxy-enforce` installs the consumer's route and egress filter from outside through `podman unshare nsenter`.
A consumer without `CAP_NET_ADMIN` cannot remove them.
The squid container uses `CAP_NET_ADMIN` only inside its own namespace.
Nothing touches the host's firewall.

## Requirements and limits

- Consumers must resolve external names to real addresses.
  A transparent consumer connects to the resolved address.
  The route sends that connection to squid.
  `just test-dns` checks the resolution.
- Squid checks that the Host header or the SNI resolves to the address the consumer connected to.
  Squid and the consumers ask the same upstream resolvers through aardvark-dns.
  `negative_dns_ttl 1 second` lowers squid's minimum cache time for answers from one minute to one second.
  Squid then keeps an answer only for its record TTL.
  Several upstream resolvers without a shared cache can still hand out different addresses within one TTL.
  The check then fails, and squid answers 409.
  A TLS client sees the 409 as a failed handshake.
  Explicit mode skips the check.
- The pass driver decrypts the secret on every container start and restart.
  gpg-agent and pinentry must be reachable from the systemd user manager at that moment.
  The graphical session must import `DISPLAY` and `WAYLAND_DISPLAY` into the user manager before forwardproxy starts.
- The route and the nftables rules of a consumer vanish when the consumer restarts.
  A consumer unit runs `forwardproxy-enforce apply` in `ExecStartPost=`.
  A consumer restarted by hand needs the command again.
- Squid does not speak HTTP/3.
  `forwardproxy-enforce` drops all consumer UDP except DNS.
  Clients then fall back from QUIC to TCP.
- Consumers on the `forwardproxy` network have no egress while the proxy is down.
  That includes machines without the domain drop-in.
- `forwardproxy-enforce` needs `ip`, `nft` and `nsenter` on the host.
- Squid reopens `/dev/stdout` for its access log.
  `LogDriver=passthrough` gives the container no pipe and does not work.

## Layout

| Path | Content |
| --- | --- |
| `Containerfile` | Builder stage for the MoonBit binary and the Debian trixie squid image |
| `justfile` | Build, operation and test recipes |
| `tag` | Image version |
| `cmd/forwardproxy` | Entrypoint `main` |
| `app` | `run` with its side effects, and the `execv` stub |
| `parent` | Parser of the parent URL |
| `settings` | Resolution of realm, principal and KDC |
| `render` | krb5.conf, squid.conf, nftables and ktutil text |
| `procfs` | Parsers of `/proc/net/route` and `/proc/self/mountinfo` |
| `example` | Consumer unit example |

`just moon-test` checks and tests the MoonBit module.
The consumer-side script lives in `bin/forwardproxy-enforce` at the repository root.
Home Manager installs it into `~/.local/bin`.
