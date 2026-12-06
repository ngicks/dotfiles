# `inputs` arrives through extraSpecialArgs from the host config in flake.nix.
# devenv-home-base.nix passes an empty set, so nothing gets rooted inside the
# container image.
{ config, pkgs, inputs, ... }:

let
  homeManagerCli = pkgs.lib.optional (inputs ? home-manager)
    inputs.home-manager.packages.${pkgs.stdenv.hostPlatform.system}.home-manager;
  # Every locked input, including the ones reached through other inputs.
  # Names stay flat: a nested name would put a link under a directory that is
  # itself a symlink into the store, which home-manager's file install
  # rejects. `follows` edges resolve to the same store path and are dropped.
  flakeInputPaths =
    let
      # Breadth-first, so a top-level input keeps its own name.
      walk = prefix: attrs:
        pkgs.lib.mapAttrsToList (name: input: { name = "${prefix}${name}"; path = input.outPath; }) attrs
        ++ pkgs.lib.concatLists (pkgs.lib.mapAttrsToList
          (name: input: walk "${prefix}${name}--" (input.inputs or { })) attrs);
      addUnique = acc: e:
        if builtins.elem e.path (builtins.attrValues acc) then acc
        else acc // { ${e.name} = e.path; };
    in
    builtins.foldl' addUnique { } (walk "" (removeAttrs inputs [ "self" ]));
  goimports = pkgs.runCommand "goimports" { } ''
    mkdir -p $out/bin
    ln -s ${pkgs.gotools}/bin/goimports $out/bin/goimports
  '';
  # nixpkgs' typescript (7.x, the former typescript-go) installs the Go
  # binary only as `tsc`; nvim-lspconfig's tsgo config spawns `tsgo --lsp`.
  tsgo = pkgs.runCommand "tsgo" { } ''
    mkdir -p $out/bin
    ln -s ${pkgs.typescript}/bin/tsc $out/bin/tsgo
  '';
in
{
  home.username = builtins.getEnv "USER";
  home.homeDirectory = builtins.getEnv "HOME";

  home.stateVersion = "26.05";

  home.sessionPath = [
    "$HOME/.nix-profile/bin"
    "$HOME/.local/bin"
  ];

  home.sessionVariables = {
      MISE_TRUSTED_CONFIG_PATHS = "$HOME/.config/mise/mise.toml:$HOME/.dotfiles/config/mise/mise.toml";
      LIBCLANG_PATH = "${pkgs.llvmPackages.libclang.lib}/lib";
      LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath [
        # rust and realted need this
        pkgs.stdenv.cc.cc.lib
      ];

      # PLAYWRIGHT_BROWSERS_PATH is set by loginscript env/00_playwright.sh
      # (shared store under gitrepo/__global_storage); setting it here would be
      # baked into the devenv image and clobber the path run-devenv.sh hands in.
      # Skip the host-requirement check, which fails on non-NixOS/WSL.
      PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";
  };

  # Scripts in ./bin ship into ~/.local/bin as-is; recursive linking keeps
  # the directory itself real so other entries (e.g. .local/bin/override
  # below) and manually installed binaries can coexist.
  home.file.".local/bin" = {
    source = ../../bin;
    recursive = true;
  };

  # golangci-lint v2 must outrank mise's v1/v2 and any stale $GOBIN copy on PATH.
  # Drop the nix binary into the existing ~/.local/bin/override dir, which
  # env/99_override.sh already prepends to PATH, so the bare `golangci-lint`
  # resolves here. (mise keeps its v1/v2 go-backend entries for nvim's detection.)
  home.file.".local/bin/override/golangci-lint".source =
    "${pkgs.golangci-lint}/bin/golangci-lint";

  xdg.configFile."nix" = {
    source = ../../config/nix;
    recursive = true;
  };

  # Neither the fetched flake input trees nor the CLI behind
  # `nix run .#home-manager` are GC roots on their own, so
  # `nix-collect-garbage` drops them and the next switch downloads them again.
  # Linking them into the generation puts them in the profile's closure, which
  # is rooted. This is not extra disk usage: they sit in the store anyway.
  xdg.dataFile = pkgs.lib.mapAttrs'
    (name: path: pkgs.lib.nameValuePair "nix-flake-inputs/${name}" { source = path; })
    flakeInputPaths;

  # Quadlet units live here, NOT in ~/.config/containers: `podman-static-dist
  # install` replaces ~/.config/containers with a symlink to its bundled
  # etc/containers and aborts if it is a real directory.
  # config/environment.d/75-podman.conf adds this path and the machine-local
  # ~/.config/quadlet-env to QUADLET_UNIT_DIRS. quadlet-env is left unmanaged
  # so that it stays writable; loginscript env/02_podman.sh creates it.
  xdg.configFile."quadlet" = {
    source = ../../config/quadlet;
    recursive = true;
  };

  xdg.configFile."environment.d" = {
    source = ../../config/environment.d;
    recursive = true;
  };

  # Per-file links: podman-static-dist also links its units into
  # ~/.config/systemd/user, so the directory itself must stay real.
  xdg.configFile."systemd" = {
    source = ../../config/systemd;
    recursive = true;
  };

  xdg.configFile."autostart" = {
    source = ../../config/autostart;
    recursive = true;
  };

  imports = [
    ./devenv-core.nix
    ./cmdman
    ./crabswarm
    ./dotfilesmgr
    ./fzf
    ./lazygit
    ./mise
    ./nvim
    ./tmux
    ./wezterm
    ./zellij
    ./zsh
  ];

  programs = {
    git = {
      enable = true;
    };
  };

  # Same derivation as `nix run .#home-manager`; installing it keeps it rooted.
  home.packages = homeManagerCli ++ (with pkgs; [
    # core runtimes
    nodejs
    pnpm           # JS package manager (frontend dep management)
    deno
    bun
    (python3.withPackages (ps: [ ps.setuptools ]))
    uv
    ruby
    rustup
    go_1_27

    # CLI Utilities (not managed by mise/modules)
    ripgrep        # Fast grep (rg)
    bat            # Better cat
    eza            # Better ls (replaces exa)
    fd             # Better find
    htop           # Better top
    bottom         # Better top#2
    dust           # Disk usage (dust)
    procs          # Better ps
    sd             # Better sed
    hyperfine      # Benchmarking
    just           # Command runner
    yazi           # File manager
    stow           # Symlink manager
    zoxide         # directory history navigation

    # Kubernetes/DevOps
    kubectl        # Kubernetes CLI
    kubernetes-helm # Helm
    kompose        # Docker Compose to K8s
    kops           # K8s cluster management
    sops           # Secret encryption
    age            # Encryption tool
    nerdctl        # containerd CLI
    skopeo         # OCI/container image inspection and copy
    oras           # OCI registry client for arbitrary artifacts

    # Git Tools
    gh                     # GitHub CLI
    glab                   # GitLab CLI
    git-credential-manager # Git Credential Manager (gcm)
    pass                   # Unix password store
    git-lfs                # Git Large File Storage
    git-bug                # Distributed bug tracker embedded in git (refs/bugs)

    # Protobuf
    protobuf       # protoc compiler
    buf            # Protobuf build tool
    protoc-gen-go  # Go protobuf generator
    protoc-gen-go-grpc # Go gRPC generator
    protoc-gen-connect-go # Connect-RPC Go generator
    protoc-gen-es # ES/TS protobuf generator
    grpc-gateway   # grpc-gateway generators

    # IaC/Automation
    ansible        # Automation tool

    # Media
    ffmpeg         # video thumbnails
    poppler        # PDF preview
    imagemagick    # image/font preview
    chafa          # ASCII image preview fallback
    resvg          # SVG preview

    # LSP Servers
    lua-language-server
    vscode-langservers-extracted  # html, cssls, jsonls
    marksman
    taplo
    just-lsp
    pyright
    (lib.hiPrio rust-analyzer)    # wins over rustup's proxy binary
    typescript                    # ts7 toolchain (tsc); tsgo below is the LSP entrypoint
    tsgo

    # Formatters / Linters
    kdlfmt
    prettier
    stylua
    xmlformat                     # xmlformatter

    # DAP
    vscode-js-debug               # js-debug binary for Node.js debugging

    # Rust Tools
    cargo-binstall # Prebuilt Rust binary installer (used by mise cargo backend)

    # Go Development Tools
    gopls
    goimports # extracted from gotools. See above.
    gofumpt
    go-tools       # staticcheck
    golangci-lint  # v2; prioritized over mise/$GOBIN via ~/.local/bin/override (see env/99_override.sh)
    delve
    gotests
    gomodifytags
    impl
    iferr

    # Formal Methods
    tlaplus18      # tlc, tlasany, pcal, tlatex, tlarepl (TLA+ tools 1.8)
    quint          # Quint CLI; bundles Apalache for `quint verify`
    alloy6         # Alloy 6 analyzer (GUI + `alloy6 exec` CLI)
    # Lean toolchain manager, not nixpkgs' lean4: Lean projects pin an exact
    # version in `lean-toolchain` and mathlib builds only with the pinned one.
    elan

    # System/Build Tools
    gnupg          # GPG encryption
    pinentry-qt    # Qt pinentry for GPG (also bundles a bin/pinentry-curses)
    # terminal pinentry; bin/pinentry.sh falls back to it without a display. pinentry-qt
    # ships its own bin/pinentry-curses, so hiPrio lets this dedicated package win
    # the buildEnv collision instead of failing the home-manager-path build.
    (lib.hiPrio pinentry-curses)
    gnumake        # Make build tool
    gcc            # GNU C compiler
    glibc
    llvmPackages.libclang  # libclang for bindgen (cargo builds)
    stdenv.cc.cc.lib       # libstdc++ (needed by libclang)
    jq             # JSON processor
    yq             # YAML/JSON processor
    xsel           # Clipboard utility
    libyaml        # YAML library

    # Traditional Unix utilities (container compatibility)
    gawk           # GNU awk
    gnused         # GNU sed
    gnugrep        # GNU grep
    watch          # periodic command runner (procps)
    # envsubst. GNU's, not nixpkgs' `envsubst` (a8m): only GNU's takes a
    # SHELL-FORMAT argument that limits which variables get substituted.
    gettext

    # Terminal support
    ncurses        # Terminfo database for less/vim/etc

    # Compression utilities
    zlib
    xz             # XZ/LZMA compression
    zip            # Zip creation
    unzip          # Zip extraction
    p7zip          # 7-Zip archiver
    zstd           # Zstandard compression

    # Networking utilities
    curl           # HTTP client
    wget           # Download utility
    netcat         # Network utility (nc)
    dig            # DNS lookup
    iproute2       # ip, ss (Linux networking)
    traceroute     # Network path tracing

    libkrun
  ] ++ lib.optionals stdenv.hostPlatform.isLinux [
    libreoffice    # soffice: office suite / headless document conversion

    # KVM/libvirt tooling for devenv containers. The launcher can opt into
    # /dev/kvm and persistent libvirt image storage with DEVENV_KVM=1.
    libvirt        # virsh, libvirtd
    qemu_kvm       # qemu-system-* with KVM support
    virt-manager   # GUI + virt-install/virt-clone/virt-xml
    passt          # user-mode networking backend with <portForward> support
    # Not gonna use Vagrant because it is HashiCorp's (not an OSS).
    lima           # limactl: QEMU-backed Linux VMs, auto file-share + port-forward
    virtiofsd      # host-side virtio-fs daemon for lima/libvirt guest mounts
    incus          # LXD fork: system containers + QEMU VMs (needs incusd daemon)
  ]);
}
