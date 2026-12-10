{ config, pkgs, lib, username, nixpkgs-master, nixpkgs-jlink, nixpkgs-openscad, scry, superstack-cli, ... }:

{
  # Nix base settings
  nixpkgs.config.allowUnfree = true;
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 3d";
  };

  # Boot & kernel
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 5;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelParams = [ "i8042.dumbkbd=1" ]; # Lenovo keyboard quirk
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Hardware & firmware
  hardware.enableAllFirmware = true;
  hardware.graphics.enable = true;
  hardware.graphics.extraPackages = with pkgs; [
    intel-media-driver               # VA-API video encoding and decoding
    vpl-gpu-rt                       # Quick Sync runtime, for OBS hardware encoding
  ];
  hardware.bluetooth.enable = true;
  hardware.i2c.enable = true; # DDC/CI for ddcutil
  services.fwupd.enable = true;
  services.hardware.bolt.enable = true;
  nixpkgs.config.segger-jlink.acceptLicense = true;
  nixpkgs.config.permittedInsecurePackages = [ "segger-jlink-qt4-970" ];
  services.udev.packages = with pkgs; [ saleae-logic-2 segger-jlink nrf-udev ];

  # Remap Lenovo Copilot key, Caps Lock to esc on tap / ctrl on hold, Cmd+arrows to Home/End/PgUp/PgDn,
  # Cmd+Backspace to delete to line start, and Cmd+Space straight through without waiting on the dictation hold
  services.keyd = {
    enable = true;
    keyboards.default = {
      ids = [ "*" "-2333:6666" ]; # ydotoold, so dictated text is not remapped
      settings = {
        global.chord_timeout = 10;
        main."leftmeta+leftshift+f23" = "leftmeta";
        main.capslock = "overload(control, esc)";
        main.space = "overloadt(dictate, space, 200)";
        meta = { left = "home"; right = "end"; up = "pageup"; down = "pagedown"; backspace = "macro(S-home backspace)"; space = "M-space"; };
        dictate = { };
      };
    };
  };

  # Power buttons (niri handles sleep, along with the script below)
  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
    HandlePowerKey = "ignore";
    HandleSuspendKey = "ignore";
  };

  # Power notifications and tasks
  services.udev.extraRules = ''
    SUBSYSTEM=="power_supply", KERNEL=="ADP0", ENV{POWER_SUPPLY_ONLINE}=="0", ACTION=="change", TAG+="systemd", ENV{SYSTEMD_WANTS}+="ac-unplug-suspend.service"
    SUBSYSTEM=="power_supply", KERNEL=="ADP0", ACTION=="change", TAG+="systemd", ENV{SYSTEMD_WANTS}+="ac-notifications.service"
    SUBSYSTEM=="power_supply", KERNEL=="ADP0", ENV{POWER_SUPPLY_ONLINE}=="0", ACTION=="change", TAG+="systemd", ENV{SYSTEMD_WANTS}+="battery-charge-limit.service"
  '';

  systemd.services.ac-unplug-suspend = {
    serviceConfig.Type = "oneshot";
    script = ''
      # Grace period so unplugging to open the lid right away doesn't suspend
      sleep 30

      grep -q closed /proc/acpi/button/lid/LID0/state || exit 0
      [ "$(cat /sys/class/power_supply/ADP0/online)" = 0 ] || exit 0

      systemctl suspend
    '';
  };

  systemd.services.ac-notifications = {
    serviceConfig.Type = "oneshot";
    path = with pkgs; [ util-linux libnotify ];
    script = ''
      rd=/run/user/$(id -u ${username})
      [ -S "$rd/bus" ] || exit 0

      if [ "$(cat /sys/class/power_supply/ADP0/online)" = 1 ]; then
        message="Plugged in"
      else
        message="Unplugged"
      fi
      runuser -u ${username} -- env XDG_RUNTIME_DIR="$rd" DBUS_SESSION_BUS_ADDRESS="unix:path=$rd/bus" notify-send "Power" "$message"
    '';
  };

  systemd.user.services.battery-notifications = {
    wantedBy = [ "default.target" ];
    path = with pkgs; [ coreutils libnotify ];
    script = ''
      notified=0; suspended=0
      while true; do
        level=$(cat /sys/class/power_supply/BAT0/capacity)
        if [ "$(cat /sys/class/power_supply/BAT0/status)" = "Discharging" ]; then
          if [ $level -le 5 ] && [ $suspended -eq 0 ]; then
            suspended=1; systemctl suspend
          elif [ $level -le 10 ] && [ $notified -lt 2 ]; then
            notified=2; notify-send -t 5000 "Battery Low" "$level% remaining"
          elif [ $level -le 20 ] && [ $notified -lt 1 ]; then
            notified=1; notify-send -t 3000 "Battery Low" "$level% remaining"
          fi
        else
          notified=0; suspended=0
        fi
        sleep 60
      done
    '';
  };

  services.tlp = {
    enable = true;
    settings = {
      CPU_SCALING_GOVERNOR_ON_AC = "performance";
      CPU_SCALING_GOVERNOR_ON_BAT = "powersave";
      STOP_CHARGE_THRESH_BAT0 = 1;
    };
  };

  # The battery gauge drifts while held at 80%, so charge to full before the Monday evening unplug
  systemd.services.battery-fullcharge = {
    startAt = "Mon 15:00";
    serviceConfig.Type = "oneshot";
    serviceConfig.ExecStart = "${config.services.tlp.package}/bin/tlp fullcharge BAT0";
  };
  systemd.timers.battery-fullcharge.timerConfig.Persistent = true;

  systemd.services.battery-charge-limit = {
    serviceConfig.Type = "oneshot";
    serviceConfig.ExecStart = "${config.services.tlp.package}/bin/tlp setcharge BAT0";
  };

  services.battui.enable = true;
  services.launtui.enable = true;

  # Audio
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
    extraConfig.pipewire."50-raop-latency"."context.modules" = [{
      name = "libpipewire-module-raop-discover";
      args."stream.rules" = [{
        # only the HiFiBerry. Blocks stray AirPlay receivers (e.g. a MacBook) from stealing playback
        matches = [{ "raop.hostname" = "~hifiberry"; }];
        actions."create-stream"."stream.props"."sess.latency.msec" = 2000;
        # Pin to the dummy driver. Otherwise any mic opening moves the sink onto
        # the mic's clock, and the timestamp jump makes the receiver drop out
        actions."create-stream"."stream.props"."node.group" = "pipewire.dummy";
      }];
    }];
  };
  # The RAOP sink unloads itself on a rejected AirPlay handshake and logs the status only at info level
  systemd.user.services.pipewire.environment.PIPEWIRE_DEBUG = "W,mod.raop*:I";
  systemd.services.airplay-rescan = {
    description = "Re-scan AirPlay/RAOP sinks after resume";
    after    = [ "suspend.target" ];
    wantedBy = [ "suspend.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.systemd}/bin/systemctl --user --machine=${username}@.host restart pipewire.service";
    };
  };

  # Dictation. keyd listen needs root, so voxtype-space relays the dictate layer to voxtype running as the user
  systemd.user.services.voxtype = {
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    # ydotool, because wtype numbers keys by first appearance and capitals that
    # land on modifier keycodes get dropped
    path = [ pkgs.ydotool ];
    environment.YDOTOOL_SOCKET = config.environment.variables.YDOTOOL_SOCKET;
    serviceConfig.ExecStart = "${pkgs.voxtype}/bin/voxtype --no-hotkey daemon";
    # The log holds every transcript, so keep it out of the journal and on tmpfs, cleared on each start
    serviceConfig.StandardOutput = "truncate:%t/voxtype.log";
    # A log flood once filled the runtime tmpfs, so stop voxtype at 64 MB and let the restart clear the log
    serviceConfig.LimitFSIZE = "64M";
    serviceConfig.Restart = "on-failure";
    # Voxtype colours its log even when writing to a file
    environment.NO_COLOR = "1";
  };
  programs.ydotool.enable = true;
  systemd.services.voxtype-space = {
    wantedBy = [ "multi-user.target" ];
    after = [ "keyd.service" ];
    partOf = [ "keyd.service" ];
    path = with pkgs; [ keyd util-linux coreutils voxtype ];
    # keyd listen exits whenever keyd restarts and the socket appears late, so reconnect until it is there
    serviceConfig.Restart = "always";
    serviceConfig.RestartSec = 1;
    script = ''
      keyd listen | while read -r event; do
        case $event in
          +dictate) action=start ;;
          -dictate) action=stop ;;
          *) continue ;;
        esac
        runuser -u ${username} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${username}) voxtype record $action
      done
    '';
  };

  # Networking
  networking.hostName = "mist";
  networking.wireless.iwd.enable = true;
  networking.firewall.allowedTCPPorts = [ 4000 ]; # Jekyll dev server, for phone testing
  services.tailscale = {
    enable = true;
    openFirewall = true;
  };
  # Per-link DNS, so Tailscale only answers for its own domain
  services.resolved.enable = true;
  services.resolved.settings.Resolve.MulticastDNS = false; # Avahi owns mDNS

  # Swap
  zramSwap.enable = true;

  # GPG agent
  programs.gnupg.agent = {
    enable = true;
    pinentryPackage = pkgs.pinentry-curses;
  };

  # mDNS
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    # PipeWire RAOP discovery keys tunnels by mDNS name only, so the HiFiBerry's
    # link-local IPv6 record shadows its IPv4 one and the AirPlay sink never appears
    settings.server.use-ipv6 = false;
  };

  # Printers
  services.printing.enable = true;
  networking.firewall.allowedUDPPorts = [ 2021 ]; # Bambu printer LAN discovery

  # Local file sharing (opens 53317 TCP/UDP for discovery and transfer)
  programs.localsend.enable = true;

  # Removable drives
  services.udisks2.enable = true;
  systemd.user.services.udiskie = {
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig.ExecStart = "${pkgs.udiskie}/bin/udiskie --automount --notify --no-tray";
  };

  # Encrypted Storage Box vault at ~/vault
  systemd.user.services.vault = {
    wantedBy = [ "default.target" ];
    path = [ pkgs.openssh pkgs.pass "/run/wrappers" ]; # fusermount3
    # The rclone config password is in pass, so mounting fails and retries until pass is unlocked
    environment.RCLONE_PASSWORD_COMMAND = "env PASSWORD_STORE_GPG_OPTS=--pinentry-mode=error pass show rclone/config";
    serviceConfig = {
      Type = "notify";
      ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p %h/vault";
      ExecStart = "${pkgs.rclone}/bin/rclone mount vault: %h/vault --vfs-cache-mode full";
      Restart = "on-failure";
      RestartSec = 30;
    };
  };

  # SSH
  services.openssh = {
    enable = true;
    ports = [ 3439 ];
    openFirewall = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = true;
      MaxAuthTries = 3;
      ClientAliveInterval = 15;
      ClientAliveCountMax = 3;
    };
  };

  # Localisation
  time.timeZone = "Europe/Stockholm";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "us";

  # Fonts
  fonts.packages = with pkgs; [
    nerd-fonts.anonymice
    nerd-fonts.roboto-mono
    noto-fonts-color-emoji
    geist-font # video-edit animation labels
    dinish     # video-edit titles, captions and animation headings
  ];

  # Desktop & lockscreen
  programs.niri.enable = true;
  services.gnome.gnome-keyring.enable = false;
  programs.hyprlock.enable = true;
  # The hyprlock module enables hypridle for idle tracking, which we do not use.
  services.hypridle.enable = lib.mkForce false;

  # Locks on `loginctl lock-session` and before every suspend, whatever asked for it
  services.systemd-lock-handler.enable = true;
  systemd.user.services.hyprlock = {
    description = "Lock the screen";
    path = with pkgs; [ coreutils systemd ];
    onSuccess = [ "unlock.target" ];
    partOf    = [ "lock.target" ];
    before    = [ "lock.target" ];
    wantedBy  = [ "lock.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.hyprlock}/bin/hyprlock --immediate-render --no-fade-in";
      # hyprlock cannot fork once locked, so hold the job until niri reports the lock.
      # Stays under logind's 5 s inhibitor delay, so a failed lock still lets the suspend run
      ExecStartPost = pkgs.writeShellScript "wait-until-locked" ''
        for _ in $(seq 30); do
          [ "$(loginctl show-session auto --property=LockedHint --value)" = yes ] && exit 0
          sleep 0.1
        done
      '';
      Restart = "on-failure";
      RestartSec = 0;
    };
  };

  programs.dconf = {
    enable = true;
    profiles.user.databases = [{
      settings."org/gnome/desktop/interface".color-scheme = "prefer-dark";
    }];
  };
  services.greetd = {
    enable = true;
    settings = rec {
      initial_session = {
        command = "${pkgs.niri}/bin/niri-session";
        user = username;
      };
      default_session = initial_session;
    };
  };
  xdg.mime.defaultApplications = {
    "text/html" = "firefox.desktop";
    "application/xhtml+xml" = "firefox.desktop";
    "x-scheme-handler/http" = "firefox.desktop";
    "x-scheme-handler/https" = "firefox.desktop";
    "application/pdf" = "firefox.desktop";
    "image/png" = "firefox.desktop";
    "image/jpeg" = "firefox.desktop";
    "image/gif" = "firefox.desktop";
    "image/webp" = "firefox.desktop";
    "image/svg+xml" = "firefox.desktop";
    "image/bmp" = "firefox.desktop";
    "image/avif" = "firefox.desktop";
  };

  # The LG UltraFine 5K sometimes wakes announcing both DisplayPort tiles and niri enables the duplicate
  # as a nameless phantom output (niri#1921), so turn off any nameless output while the LG is connected
  systemd.user.services.ultrafine-tile-off = {
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    path = with pkgs; [ niri jq libnotify ];
    script = ''
      drop_tile() {
        niri msg --json outputs | jq -r '
          [.[]] as $outs
          | if ($outs | any(.make == "LG Electronics" and .model == "LG UltraFine"))
            then $outs[] | select(.make == "Unknown" and .model == "Unknown" and .current_mode != null) | .name
            else empty
            end' |
        while read -r conn; do
          niri msg output "$conn" off
          notify-send "Display" "Disabled 5K duplicate tile ($conn)"
        done
      }
      drop_tile
      niri msg --json event-stream | jq --unbuffered -r 'select(.WorkspacesChanged) | "event"' |
      while read -r _; do drop_tile; done
    '';
  };

  # Shell
  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestions.enable = true;
    autosuggestions.strategy = [ "history" "completion" ];
    syntaxHighlighting.enable = true;
    histFile = "$HOME/.local/state/zsh/history";
    # Plugins with no NixOS module of their own. mkAfter so they load after
    # syntax-highlighting (history-substring-search must come after it).
    interactiveShellInit = lib.mkAfter ''
      source /run/current-system/sw/share/zsh/plugins/zsh-history-substring-search/zsh-history-substring-search.zsh
      source /run/current-system/sw/share/zsh/plugins/you-should-use/you-should-use.plugin.zsh
    '';
  };
  environment.sessionVariables.ZDOTDIR = "$HOME/.config/zsh";

  # Editor
  programs.neovim = {
    enable = true;
    defaultEditor = true;
  };

  # User
  users.users.${username} = {
    isNormalUser = true;
    extraGroups = [ "wheel" "dialout" "ydotool" ];
    shell = pkgs.zsh;
    initialPassword = "changeme";
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILbUyYSBFm1JuOP0dWsuy9P02o2fvzG3oUeI2rsupBmi raj@ipad"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG30AAEq/at4v6HPcINPIaYaiuF3UokvzRUZtw5Jr1TY raj@iphone"
    ];
  };

  # Packages
  environment.systemPackages = with pkgs; [
    # Desktop related
    brightnessctl                    # internal display brightness
    cliphist                         # clipboard history
    ddcutil                          # external monitor brightness
    libnotify                        # notify-send
    mako                             # notifications
    playerctl                        # media keys
    pulseaudio                       # pactl (talks to pipewire-pulse)
    swaybg                           # wallpaper
    udiskie                          # drive mounting (udiskie-umount)
    voxtype                          # dictation
    wl-clipboard                     # wl-copy, wl-paste
    xwayland-satellite               # X11 app support

    # Shell plugins
    zsh-completions
    zsh-history-substring-search
    zsh-you-should-use

    # Terminal apps & tools
    bluetui                          # Bluetooth TUI
    btop                             # system monitor
    chromaprint                      # audio fingerprints (fpcalc)
    claude-code
    cloc                             # counts lines of code
    csvlens                          # CSV viewer
    czkawka                          # duplicate and similar photo finder
    dtach                            # keeps Yazi running while its window is closed
    exiftool                         # photo and video metadata
    eza                              # ls/tree
    fd                               # find alternative
    ffmpeg
    foot                             # terminal
    fzf                              # fuzzy finder
    gh                               # Github CLI
    git
    gnupg                            # gpg
    herdr                            # terminal multiplexer
    hledger                          # plain text accounting
    icloudpd                         # iCloud Photos downloader
    impala                           # Wi-Fi TUI
    jq                               # JSON processor
    libheif                          # HEIC conversion (heif-dec)
    libqalculate                     # qalc
    librsvg                          # rsvg-convert, SVG to PNG
    llama-cpp-vulkan                 # local LLMs on the iGPU
    stable-diffusion-cpp-vulkan      # image generation on the iGPU
    monolith                         # bundles a web page into one HTML file
    netcat-openbsd                   # nc (zsh prompt)
    nrfconnect                       # nRF Connect for Desktop (Power Profiler app)
    obs-cmd                          # controls OBS from the niri recording keybind
    pandoc                           # document converter
    pass                             # password manager
    poppler-utils                    # PDF utils
    rclone                           # Dropbox and Storage Box access
    ripgrep                          # rg
    scry.packages.${pkgs.stdenv.hostPlatform.system}.scry # email client
    segger-jlink                     # J-Link debugger software
    superstack-cli.packages.${pkgs.stdenv.hostPlatform.system}.superstack
    trash-cli                        # rm alias
    unzip
    vhs                              # Generates terminal GIFs
    wiremix                          # PipeWire TUI mixer
    yazi                             # file manager
    zoxide                           # cd
    zip

    # Languages & LSPs
    clang                            # C/C++ toolchain
    clang-tools                      # clangd, clang-format
    gcc-arm-embedded                 # Toolchain for ARM microcontrollers
    gnumake                          # make
    go
    gopls                            # Go LSP
    lua
    lua-language-server              # Lua LSP
    markdown-oxide                   # markdown LSP
    marp-cli                         # markdown slides
    nil                              # nix LSP
    nodejs                           # node + npm
    # Nordic nRF tools. NRF_PROBE_PATH moves from the nrfutil wrapper onto nrfutil-device, so an NCS
    # toolchain's bundled nrfutil-device no longer inherits it and starts this mismatched probe worker
    ((nrfutil.withExtensions [
        "nrfutil-device"
        "nrfutil-91"
    ]).overrideAttrs (old: {
      buildCommand = old.buildCommand + ''
        sed -i '/NRF_PROBE_PATH/d' "$out/bin/nrfutil"
        wrapProgram "$out/bin/nrfutil-device" --set NRF_PROBE_PATH "$out/lib/nrfutil-device"
      '';
    }))
    (python3.withPackages (p: [
        p.beancount                  # plain text accounting (bean-check, bean-report)
        p.beangulp                   # beancount importer framework
        p.beanquery                  # beancount SQL queries (bean-query)
        p.imagehash                  # perceptual image hashes
        p.kicad-python               # KiCad IPC API client (kipy)
        p.logic2-automation          # Saleae Logic 2 automation client
        p.pillow-heif                # HEIC support for Pillow
        p.ppk2-api                   # Nordic PPK2 power profiler client
    ]))
    python3Packages.weasyprint       # HTML → PDF CLI
    ruff                             # python linter/formatter
    tree-sitter                      # Parser CLI for nvim-treesitter
    typescript
    typescript-language-server       # TypeScript LSP
    vscode-langservers-extracted     # html/css/json/eslint LSPs

    # GUI apps
    bambu-studio                     # 3D printer slicer
    blender                          # 3D modelling
    chromium
    drawio                           # diagrams
    firefox
    freecad                          # 3D CAD
    gnumeric                         # spreadsheet, ssconvert
    kicad                            # PCB design tools
    nanovna-qt                       # vector network analyser
    openscad-unstable                # code-based 3D CAD
    (makeDesktopItem {
      name = "nanovna-qt";
      desktopName = "NanoVNA-QT";
      exec = "${nanovna-qt}/bin/vna_qt";
      terminal = false;
      categories = [ "Science" ];
    })
    pear-desktop                     # YouTube Music client (tray, MPRIS)
    postman                          # API client
    prismlauncher                    # Minecraft launcher
    roomeqwizard                     # room acoustics measurement
    saleae-logic-2                   # logic analyzer (unfree)
    (callPackage ./simsmith.nix { }) # Smith chart simulator
    vesktop                          # Discord client (tray)
    vlc                              # media player
  ];

  # Screen and webcam recording for social media videos
  programs.obs-studio.enable = true;

  # Mail
  programs.thunderbird.enable = true;

  # Games
  programs.steam.enable = true;

  # Specific to projects & apps
  programs.direnv.enable = true;
  programs.nix-ld.enable = true; # Required for prebuilt linux binaries (eg. nrfutil)
  programs.nix-ld.libraries = with pkgs; [
    stdenv.cc.cc
    zlib
    libidn2
    libunistring
    gnutls
    gmp
    libkrb5
    libxcrypt-legacy
    e2fsprogs
    ncurses
  ];
  nixpkgs.overlays = [
    (final: prev:
    let
      master = import nixpkgs-master {
        inherit (prev.stdenv.hostPlatform) system;
        config.allowUnfree = true;
      };
      jlink = import nixpkgs-jlink {
        inherit (prev.stdenv.hostPlatform) system;
        inherit (prev) config;
      };
      openscad = import nixpkgs-openscad {
        inherit (prev.stdenv.hostPlatform) system;
      };
    in
    {
      # Prevent chrome bugging us for passwords
      chromium = prev.chromium.override {
        commandLineArgs = "--password-store=basic";
      };
      inherit (master) claude-code;
      inherit (jlink) segger-jlink segger-jlink-headless;
      inherit (openscad) openscad-unstable;
      # Upstream AppImage: the nixpkgs build takes hours and crashes once the
      # Bambu network plugin loads, while the AppImage ships the libraries the plugin expects
      bambu-studio = prev.appimageTools.wrapType2 rec {
        pname = "bambu-studio";
        version = "02.08.02.61";
        src = prev.fetchurl {
          url = "https://github.com/bambulab/BambuStudio/releases/download/v${version}/BambuStudio_ubuntu24.04-v${version}-20260820225108.AppImage";
          hash = "sha256-1QGxA/rFQkUT7A6Na8FF+zBxneLH2U1zINcjdAyBp/0=";
        };
        extraPkgs = pkgs: with pkgs; [
          webkitgtk_4_1 libsoup_3 glib-networking libsecret
          gst_all_1.gstreamer gst_all_1.gst-plugins-base gst_all_1.gst-plugins-good gst_all_1.gst-plugins-bad
        ];
        # The app looks for the CA bundle at a Fedora path and asks on every start otherwise.
        # GLib only loads the glib-networking TLS module from a listed directory.
        # WebKit's GPU buffer handoff to the web views blanks and flickers on Wayland
        profile = ''
          export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
          export GIO_EXTRA_MODULES=/usr/lib64/gio/modules
          export WEBKIT_DISABLE_COMPOSITING_MODE=1
          export WEBKIT_DISABLE_DMABUF_RENDERER=1
        '';
        extraInstallCommands =
          let contents = prev.appimageTools.extract { inherit pname version src; };
          in ''
            install -Dm644 ${contents}/BambuStudio.desktop $out/share/applications/bambu-studio.desktop
            install -Dm644 ${contents}/BambuStudio.png $out/share/icons/hicolor/128x128/apps/BambuStudio.png
            substituteInPlace $out/share/applications/bambu-studio.desktop --replace-fail 'Exec=AppRun' 'Exec=bambu-studio'
          '';
      };
      # Adds the Parakeet engine. Temporary fix: 1.3.2 stops the feedback sound stream spinning on
      # ALSA POLLERR and filling the log. Drop the overrideAttrs once nixos-unstable has 1.3.2 or later
      voxtype = (prev.voxtype.override { onnxSupport = true; }).overrideAttrs (finalAttrs: old: {
        version = "1.3.2";
        src = prev.fetchFromGitHub {
          owner = "peteonrails";
          repo = "voxtype";
          tag = "v${finalAttrs.version}";
          hash = "sha256-PtnVXhyOqUb11bmpwGBY9l5e3fDbkPQfDr7/lHaplZ0=";
        };
        cargoHash = "sha256-M4RwhRlXdhNcwVpeRBTFNh2SXtq7th6WyR49QK+r91k=";
        # These tests need curl, python3 or a keystroke tool, which the build sandbox lacks
        checkFlags = (old.checkFlags or [ ]) ++ map (test: "--skip=${test}") [
          "daemon::tests::history_excludes_delivery_destination_before_post_hook_restores_focus"
          "meeting::announce::tests::fetch_keeps_only_a_clip_with_the_pinned_sha"
          "meeting::waveform::tests::a_meeting_folder_gives_both_tracks_and_caches_them"
          "meeting::waveform::tests::mixed_stands_in_for_the_mic_and_no_audio_is_an_error"
          "output::paste::tests::fake_clipboard::paste_restore_follows_the_clipboard_rules"
        ];
        # dbus-run-session for the tray tests
        nativeCheckInputs = (old.nativeCheckInputs or [ ]) ++ [ prev.dbus ];
      });
    })
  ];

  system.stateVersion = "25.11";
}
