# forwardproxy

forwardproxy is a squid container that forwards traffic either through a corporate parent proxy or directly to the internet.
It picks the route by itself and follows network changes while it runs.
Host tools and containers use it as an explicit proxy on port 21328.
Squid also intercepts tcp/80 and tcp/443 of containers on the `forwardproxy` podman network.
Those containers need no proxy settings.
One podman secret holds the parent URL with the domain credentials.
The keytab derived from the credentials lives only on tmpfs.

## Two routes

- Upstream mode sends every request to the parent proxy.
  Squid authenticates to the parent with Kerberos (Negotiate).
- Direct mode sends every request straight to the origin servers.
  It needs neither the parent nor Kerberos.

The entrypoint `forwardproxy run` supervises squid and decides the route.
It opens a TCP connection to the parent's host and port from the secret every 10 seconds.
A connection attempt has a 3 second timeout, and a name that does not resolve counts as a failure.
Two results in a row that contradict the current state switch the route, so a switch takes 20 to 30 seconds.
Upstream mode also needs a keytab, which the entrypoint builds the first time the parent is reachable.
The entrypoint then renders the other squid.conf and sends squid a SIGHUP.
Every switch appears in the log as one line, for example `forwardproxy: route: direct -> upstream (parent proxy.corp.example.com:8080 reachable, keytab ready)`.
Clients keep the same proxy settings in both modes.
Direct mode inside the office network fails like any direct connection there.

## On and off per machine

The machine-local drop-in `~/.config/quadlet-env/forwardproxy.container.d/10-domain.conf` is the switch.
A machine with the drop-in starts the proxy with every graphical login, whatever network it is on.
A machine without the drop-in never starts the proxy.
On a machine with the drop-in, the proxy picks its route by itself, as the previous section describes.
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
  The command routes the consumer's traffic to the squid container and blocks every other destination except DNS.
  The squid container intercepts tcp/80 and tcp/443, forwards udp/443 and rejects everything else.
- A consumer can combine both modes.
- A container started with `podman run` becomes a transparent consumer through an OCI hook.
  The hook runs `forwardproxy-enforce hook` at the `createRuntime` stage.
  The rules are in place before the workload starts, and a failed hook aborts the start.
- The devenv container is a transparent consumer while `forwardproxy.service` starts or runs.
  `devenv/scripts/run-devenv.sh` asks systemd for the unit state on every run.
  It then generates the hook directory under `$XDG_RUNTIME_DIR/dotfiles/devenv/oci-hooks`.
  The hook runs `bin/forwardproxy-enforce` of this repository.
  It adds `--hooks-dir`, `--network forwardproxy` and `--http-proxy=false` to the podman command.
  The devenv container then reaches only DNS and, through squid, tcp/80 and tcp/443.
  ssh and `host.containers.internal` do not work there.
- `forwardproxy-enforce apply` skips a target that already carries the current route and rules.
  `forwardproxy-enforce status` exits 1 when a target lacks them.

`example/example-consumer.container` shows a consumer unit with both modes.
The parent proxy may inspect TLS.
Consumers therefore mount the host CA bundle at `/etc/ssl/certs/ca-certificates.crt`.

## Configuration

| Item | Value |
| --- | --- |
| Image | `localhost/forwardproxy:<tag>`; the file `tag` holds the version |
| Secret | podman secret `forwardproxy-parent` (pass driver), content `http://user:password@host:port`; the unit passes it with `Secret=…,type=env` as `FORWARDPROXY_PARENT_URL` |
| `FORWARDPROXY_REALM` | Kerberos realm, equal to the AD domain. Required unless the URL user is `user%40REALM`. The value is upper-cased. |
| `FORWARDPROXY_KDC` | Optional `host[:port]` of a KDC. Kerberos otherwise discovers KDCs through DNS SRV records. |
| Ports | 21328 explicit proxy; 21329 intercepted HTTP; 21330 intercepted HTTPS |
| Networks | `forwardproxy` (10.213.28.0/24, gateway 10.213.28.1, no default route, squid at 10.213.28.2, consumers from 10.213.28.128/25); `forwardproxy-egress` for squid's own default route |
| State | tmpfs at `/run/forwardproxy` (mode 0700); the container itself lives in podman's transient store |

The units live in `config/quadlet/forwardproxy.container`, `config/quadlet/forwardproxy.network` and `config/quadlet/forwardproxy-egress.network`.

The entrypoint `/usr/local/bin/forwardproxy run` is the image's default command and the container's PID 1.
It prepares the Kerberos, TLS and nftables state and starts squid as its child.
It forwards SIGTERM, SIGINT and SIGHUP to squid and exits with squid's exit status, or 128 plus the signal number when a signal killed squid.
Squid reports readiness through `NOTIFY_SOCKET`.
The unit uses `Notify=true` and becomes active once squid listens, in either mode.
`run` exits 3 when the KDC rejects the credentials, at the start or on a later switch to the parent.
It exits 4 when the URL in the secret or the settings of the drop-in are unusable.
It exits 1 on any other error during the start.
An unreachable parent or KDC never fails the start; squid then starts in direct mode.

### What the unit must provide

- The container starts as root with podman's default capabilities plus `CAP_NET_ADMIN`.
  `run` needs `CAP_CHOWN` and `CAP_DAC_OVERRIDE`, and squid needs `CAP_SETUID` and `CAP_SETGID` to drop to the user `proxy`.
  `DropCapability=ALL` breaks the container.
- `/run/forwardproxy` is a tmpfs mount of its own.
  `run` writes the keytab there.
- The log driver hands the container pipes.
  The unit uses `k8s-file` with `max-size=10mb`, because the podman of `podman-static-dist` has no journald driver.
  The log file is `$XDG_RUNTIME_DIR/forwardproxy.log`, so it survives the removal of a container whose start failed.
  `just logs` shows the log.
- The container sits on the network `forwardproxy` at 10.213.28.2 and on the network `forwardproxy-egress`.
- `PublishPort=127.0.0.1:21328:21328` serves host tools and `just test-explicit`.
- `RestartPreventExitStatus=3 4` keeps systemd from retrying rejected credentials and unusable settings.
  Every retry would count as another failed logon toward the domain account lockout.
- `GlobalArgs=--transient-store` keeps the container's run directory and its database entry under the runroot tmpfs.
- `Secret=forwardproxy-parent,type=env,target=FORWARDPROXY_PARENT_URL` passes the parent URL.
  `type=mount` would put a copy on persistent disk, as the next section explains.

## How the credentials flow

1. podman creates the container after `ConditionPathExists=` has found the drop-in.
   The pass driver decrypts the secret with gpg.
   podman writes the URL into the OCI bundle `config.json` as the variable `FORWARDPROXY_PARENT_URL`.
2. `forwardproxy run` reads the variable, overwrites its value in the process's initial environment and removes it before it starts any child.
   `/proc/<pid>/environ` of `forwardproxy run` therefore no longer shows the URL.
   It percent-decodes the user and the password and keeps them in its memory for the whole run.
   ktutil, kinit, openssl, nft and squid never see the variable.
3. It writes `krb5.conf` to `/run/forwardproxy`.
4. The first time the parent is reachable, MIT `ktutil` builds `/run/forwardproxy/krb5.keytab` with `addent -password -p user@REALM -k 1 -f`.
   The password goes to ktutil's stdin after ktutil prompts for it.
   The password never appears in argv or the environment.
5. `kinit -k -t` proves that the keytab yields a ticket.
6. The upstream squid.conf gets `cache_peer ... login=NEGOTIATE:user@REALM`.
   `KRB5_KTNAME` points squid at the keytab.
   Squid obtains and renews its tickets from the keytab by itself.
   The keytab stays for the rest of the run, also through periods in direct mode.

`just logs` shows the reason of every failure.
- An unreachable KDC keeps squid in direct mode.
  The entrypoint tries again after 60 seconds.
  No logon reached the KDC, so the retries cannot lock the account.
  The start waits for this first attempt, which takes about 40 seconds when the KDC drops packets.
- A rejected password, an unknown user, an expired password or a locked account ends the run with exit code 3.
  The entrypoint stops squid first when it runs already.
  systemd does not retry exit code 3, so the KDC sees exactly one failed logon.
  This failure only occurs where the parent is reachable, and direct mode would not work there anyway.
- An unusable URL or an invalid realm ends the start with exit code 4, which systemd does not retry either.
- A crash of squid ends the run with squid's status, and `Restart=on-failure` restarts the unit.
  The delay between restarts grows from 10 seconds to 5 minutes.
  Each restart decrypts the secret again.

Kerberos uses the parent host exactly as the URL spells it for the `HTTP/` service principal.
`krb5.conf` sets `dns_canonicalize_hostname = fallback`.
Kerberos tries the canonical name of the parent only when the name as given fails.

### What is stored where

| Data | Location | Survives a power loss |
| --- | --- | --- |
| Parent URL, encrypted | `$PASSWORD_STORE_DIR` or `~/.password-store` (`<id>.gpg`), plus the secret's metadata in podman's graphroot | yes |
| Parent URL, decrypted | `config.json` in the container's run directory `$XDG_RUNTIME_DIR/containers/overlay-containers/<id>/userdata/` and crun's copy in `$XDG_RUNTIME_DIR/crun/<id>/`, both tmpfs; memory of `forwardproxy run` for the whole run | no |
| Container database entry | `$XDG_RUNTIME_DIR/containers/db.sql` (transient store) | no |
| Log | `$XDG_RUNTIME_DIR/forwardproxy.log` | no |
| Keytab, krb5.conf, squid.conf | `/run/forwardproxy` (tmpfs inside the container) | no |
| Kerberos tickets | squid's memory credential cache | no |

No decrypted byte reaches persistent storage.
The transient store moves the container's run directory, the OCI bundle and the database entry to the runroot.
It does not move the container's static directory `userdata/` under the graphroot.
Podman 5.7 and 6.1 copy a `type=mount` secret into that static directory, so a mounted secret would land on persistent disk even in the transient store.
Podman puts a `type=env` secret only into the OCI bundle, which the transient store keeps on tmpfs.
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
  explicitport -->|"upstream mode"| parent["corporate parent proxy"]
  interceptport -->|"upstream mode"| parent
  parent --> internet["Internet"]
  explicitport -->|"direct mode"| internet
  interceptport -->|"direct mode"| internet
```

Squid reaches the parent and the internet through the network `forwardproxy-egress`.
In upstream mode, squid sends every request to the parent with a Kerberos `Proxy-Authorization` header.
For intercepted HTTPS, squid reads the SNI from the TLS ClientHello.
Squid then opens a `CONNECT` tunnel through the parent in upstream mode.
In direct mode, squid connects to the address the consumer connected to.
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
  A consumer started with the OCI hook gets the rules on every start.
- `--hooks-dir` replaces podman's default hook directories.
  `run-devenv.sh` passes the default directories that exist again.
- Squid does not speak HTTP/3.
  The squid container forwards consumer QUIC on udp/443 to the egress network and masquerades it.
  QUIC therefore bypasses squid: it does not use the parent proxy, squid does not log it, and squid does not check its destination.
  A network that blocks direct UDP drops QUIC silently, and clients fall back to TCP after a timeout.
- The squid container rejects all other forwarded traffic with an ICMP error.
  Its `forward` chain is the single place that decides what leaves besides tcp/80 and tcp/443.
  `Sysctl=net.ipv4.ip_forward=1` in the unit enables the forwarding.
- Consumers on the `forwardproxy` network have no egress while the proxy is down.
  That includes machines without the domain drop-in.
- `forwardproxy-enforce` needs `ip`, `nft`, `nsenter` and `cksum` on the host.
  The script marks applied rules with a table comment, which old nftables and kernel versions do not support.
- A switch reconfigures squid.
  Squid closes and reopens its listening ports, and new connections are refused for a few milliseconds.
  Connections that are open keep the route they started with.
  A tunnel through a parent that has become unreachable breaks.
- Squid keeps idle connections to the parent for one minute.
  When the parent returns within that minute, the first request on such a connection can fail with 400.
- Every probe opens and closes one connection to the parent.
  The parent may log each one as a connection without a request, which is 360 lines per hour.
- Squid reopens `/dev/stdout` for its access log.
  `LogDriver=passthrough` gives the container no pipe and does not work.
- The proxy container lives in podman's transient store, and everything else lives in the normal store.
  Networks, IP leases, aardvark-dns entries, images and secrets are shared between the two.
  - `podman ps`, `podman logs`, `podman exec` and `podman inspect` see the container only with `--transient-store`.
    `forwardproxy-enforce` looks targets up in the normal store and therefore never acts on the proxy.
  - The normal store does not know that the proxy uses its image and its networks.
    `podman rmi`, `podman image prune -a`, `podman network rm`, `podman network prune` and `podman system prune` remove them while the proxy runs.
    A removed image needs `just build`.
    A removed network leaves the lease of 10.213.28.2 behind, and the proxy then fails to start with "requested ip address 10.213.28.2 is already allocated".
    `podman network rm forwardproxy` and `systemctl --user restart forwardproxy-network.service` clear the lease, and so does a reboot.
  - A power loss leaves the proxy container's static directory and its writable layer under the graphroot.
    Neither store lists them afterwards.
    Each unclean shutdown leaks one small directory.
- `forwardproxy.network` reserves 10.213.28.128/25 for consumers, so no consumer takes the proxy's address.
  podman applies `IPRange=` only when it creates the network.
  An existing network needs `podman network rm forwardproxy` and a restart of `forwardproxy-network.service`.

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
| `procfs` | Parser of `/proc/net/route` |
| `example` | Consumer unit example |

`just moon-test` checks and tests the MoonBit module.
The consumer-side script lives in `bin/forwardproxy-enforce` at the repository root.
Home Manager installs it into `~/.local/bin`.
