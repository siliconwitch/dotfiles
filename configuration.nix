{ config, pkgs, lib, username, nixpkgs-master, nixpkgs-jlink, nixpkgs-claude-desktop, scry, superstack-cli, ... }:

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

  # Keeps copied text after the app it came from closes. Skips launtui's staged passwords, which must paste only once
  systemd.user.services.wl-clip-persist = {
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.wl-clip-persist}/bin/wl-clip-persist --clipboard regular --all-mime-type-regex '(?i)^(?!x-kde-passwordManagerHint).+'";
      Restart = "on-failure";
      RestartSec = 10;
    };
  };

  # Audio
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  # AirPlay. Its own service, so the re-scan after resume doesn't cut other apps off from PipeWire
  systemd.user.services.airplay = {
    description = "AirPlay sink for the HiFiBerry";
    after    = [ "pipewire.service" "wireplumber.service" ];
    bindsTo  = [ "pipewire.service" ];
    wantedBy = [ "pipewire.service" ];
    # The RAOP sink unloads itself on a rejected AirPlay handshake and logs the status only at info level
    environment.PIPEWIRE_DEBUG = "W,mod.raop*:I";
    serviceConfig = {
      ExecStart = "${config.services.pipewire.package}/bin/pipewire -c ${(pkgs.formats.json { }).generate "airplay.conf" {
        "context.spa-libs" = {
          "audio.convert.*" = "audioconvert/libspa-audioconvert";
          "support.*" = "support/libspa-support";
        };
        "context.modules" = [
          { name = "libpipewire-module-rt"; flags = [ "ifexists" "nofail" ]; }
          { name = "libpipewire-module-protocol-native"; }
          { name = "libpipewire-module-client-node"; }
          { name = "libpipewire-module-adapter"; }
          {
            name = "libpipewire-module-raop-discover";
            args."stream.rules" = [{
              # only the HiFiBerry. Blocks stray AirPlay receivers (e.g. a MacBook) from stealing playback
              matches = [{ "raop.hostname" = "~hifiberry"; }];
              actions."create-stream"."stream.props"."sess.latency.msec" = 2000;
              # Pin to the dummy driver. Otherwise any mic opening moves the sink onto
              # the mic's clock, and the timestamp jump makes the receiver drop out
              actions."create-stream"."stream.props"."node.group" = "pipewire.dummy";
            }];
          }
        ];
      }}";
      Restart = "on-failure";
      Slice = "session.slice";
    };
  };
  systemd.services.airplay-rescan = {
    description = "Re-scan AirPlay/RAOP sinks after resume";
    after    = [ "suspend.target" ];
    wantedBy = [ "suspend.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.systemd}/bin/systemctl --user --machine=${username}@.host restart airplay.service";
    };
  };

  # Dictation. Holding space records until release, then Parakeet transcribes and ydotool types the text.
  # keyd listen needs root, so the audio, model and typing run as the user
  programs.ydotool.enable = true;
  systemd.services.dictate = let
    model = pkgs.fetchurl {
      url = "https://huggingface.co/mudler/parakeet-cpp-gguf/resolve/07a08a3a405d20c5434b9a1442f6e6cf571f57ad/tdt-0.6b-v2-q8_0.gguf";
      hash = "sha256-ICfi4aTcYMzdhVj5OxXnwNtO+IlbToLoifOmJ12BGcY=";
    };
    # Whole words, ignoring case, applied in order
    replacements = pkgs.writeText "dictate-replacements.sed" ''
      # Desktop
      s/\bnix os\b/NixOS/gI
      s/\bnixos\b/NixOS/gI
      s/\bnix pkgs\b/nixpkgs/gI
      s/\bnix packages\b/nixpkgs/gI
      s/\bnixpackages\b/nixpkgs/gI
      s/\bneo vim\b/Neovim/gI
      s/\bneovim\b/Neovim/gI
      s/\bpipe wire\b/PipeWire/gI
      s/\bwire plumber\b/WirePlumber/gI
      s/\bsystem d\b/systemd/gI
      s/\bsystemd\b/systemd/gI
      s/\bway land\b/Wayland/gI
      s/\btail scale\b/Tailscale/gI
      s/\bghostie\b/Ghostty/gI
      s/\bghosty\b/Ghostty/gI
      s/\bzish\b/zsh/gI
      s/\bpanterak\b/Panther Lake/gI
      s/\bpantherlake\b/Panther Lake/gI
      s/\bopen vino\b/OpenVINO/gI
      s/\bopelvino\b/OpenVINO/gI
      s/\bopenveno\b/OpenVINO/gI
      s/\bclaude code\b/Claude Code/gI
      s/\bclawed\b/Claude/gI
      s/\bcrawled code\b/Claude Code/gI
      s/\bdocks\b/docs/gI
      s/\bdox\b/docs/gI
      # Languages and tools
      s/\bgit hub\b/GitHub/gI
      s/\bgithub\b/GitHub/gI
      s/\btype script\b/TypeScript/gI
      s/\bjava script\b/JavaScript/gI
      s/\bsystem verilog\b/SystemVerilog/gI
      s/\bsequel lite\b/SQLite/gI
      s/\bsqlite\b/SQLite/gI
      s/\bsequalite\b/SQLite/gI
      s/\bjson\b/JSON/gI
      s/\byaml\b/YAML/gI
      s/\btoml\b/TOML/gI
      s/\btommel\b/TOML/gI
      s/\bbubble tea\b/Bubble Tea/gI
      s/\bbubblet\b/Bubble Tea/gI
      s/\blip gloss\b/Lip Gloss/gI
      s/\blipgloss\b/Lip Gloss/gI
      # Embedded and hardware
      s/\bki cad\b/KiCad/gI
      s/\bkey cad\b/KiCad/gI
      s/\bkai cad\b/KiCad/gI
      s/\bkeycad\b/KiCad/gI
      s/\bicad\b/KiCad/gI
      s/\bkicad\b/KiCad/gI
      s/\bzephyr\b/Zephyr/gI
      s/\bfree rtos\b/FreeRTOS/gI
      s/\bsoft device\b/SoftDevice/gI
      s/\bsoftdevice\b/SoftDevice/gI
      s/\blittle fs\b/LittleFS/gI
      s/\blittlefs\b/LittleFS/gI
      s/\bmcu boot\b/MCUboot/gI
      s/\bmcboot\b/MCUboot/gI
      s/\bj link\b/J-Link/gI
      s/\bsegger\b/SEGGER/gI
      s/\bsega\b/SEGGER/gI
      s/\bnrf\b/nRF/gI
      s/\bice 40\b/iCE40/gI
      s/\bice forty\b/iCE40/gI
      s/\bice fort\b/iCE40/gI
      s/\bicefort\b/iCE40/gI
      s/\biceforty\b/iCE40/gI
      s/\bi two c\b/I2C/gI
      s/\bi squared c\b/I2C/gI
      s/\bi two s\b/I2S/gI
      s/\buart\b/UART/gI
      s/\bqspi\b/QSPI/gI
      s/\bqspy\b/QSPI/gI
      s/\bspi\b/SPI/gI
      s/\bspy\b/SPI/gI
      s/\busb\b/USB/gI
      s/\bble\b/BLE/gI
      s/\bdfu\b/DFU/gI
      s/\bs one\b/S1/gI
      s/\bs two\b/S2/gI
      s/\bmauser\b/Mouser/gI
    '';
  in {
    wantedBy = [ "multi-user.target" ];
    after = [ "keyd.service" ];
    partOf = [ "keyd.service" ];
    path = with pkgs; [ keyd util-linux coreutils gnused pipewire parakeet-cpp ydotool wtype ];
    # keyd listen exits whenever keyd restarts and the socket appears late, so reconnect until it is there
    serviceConfig.Restart = "always";
    serviceConfig.RestartSec = 1;
    # setpriv execs in place, so $! is pw-record itself and SIGINT reaches it to finish the WAV header.
    # ydotool, because wtype numbers keys by first appearance and capitals that land on modifier keycodes get dropped
    script = ''
      rd=/run/user/$(id -u ${username})
      wav=$rd/dictate.wav
      as_user="setpriv --reuid=${username} --regid=${config.users.users.${username}.group} --init-groups env XDG_RUNTIME_DIR=$rd WAYLAND_DISPLAY=wayland-1 YDOTOOL_SOCKET=${config.environment.variables.YDOTOOL_SOCKET}"
      rec=
      keyd listen | while read -r event; do
        case $event in
          +dictate)
            $as_user pw-record --rate 16000 --channels 1 "$wav" &
            rec=$!
            # The microphone wakes silent and fades in over half a second, so the indicator waits for full level
            while kill -0 "$rec" 2>/dev/null && [ "$(stat -c %s "$wav" 2>/dev/null || echo 0)" -le 44 ]; do sleep 0.02; done
            [ -n "$(head -c 108 "$wav" | tail -c 64 | tr -d '\0')" ] || sleep 0.45
            # wtype, because ydotool only types ASCII
            $as_user wtype ●
            ;;
          -dictate)
            [ -n "$rec" ] || continue
            # pw-record ignores SIGINT until it has started, so resend until it exits
            while kill -INT "$rec" 2>/dev/null; do sleep 0.02; done
            wait "$rec" || true
            rec=
            text=$($as_user parakeet-cli transcribe --model ${model} --input "$wav" | sed -f ${replacements})
            rm -f "$wav"
            $as_user ydotool key --key-delay 1 14:1 14:0 # backspace over the indicator
            [ -z "$text" ] || $as_user ydotool type --key-delay 1 --key-hold 1 -- "$text"
            ;;
        esac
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

  # Out-of-memory kills: keep a unit running when the kernel kills one of its
  # processes, so one runaway app launched from foot doesn't take every terminal with it
  systemd.user.settings.Manager.DefaultOOMPolicy = "continue";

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
    claude-desktop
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
    prismlauncher                    # Minecraft launcher
    saleae-logic-2                   # logic analyzer (unfree)
    vesktop                          # Discord client (tray)
    vlc                              # media player
  ];

  # Screen and webcam recording for social media videos
  programs.obs-studio.enable = true;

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
    in
    {
      # Prevent chrome bugging us for passwords
      chromium = prev.chromium.override {
        commandLineArgs = "--password-store=basic";
      };
      inherit (master) claude-code;
      # Temporary fix: drawio needs npm-lockfile-fix, which fails its version check in nixos-unstable.
      # Drop this once https://github.com/NixOS/nixpkgs/pull/607248 reaches nixos-unstable
      inherit (master) npm-lockfile-fix;
      # Temporary fix: llama-cpp-vulkan in nixos-unstable downloads shaderc mid-build, which the sandbox blocks.
      # Drop this once https://github.com/NixOS/nixpkgs/pull/605331 reaches nixos-unstable
      inherit (master) llama-cpp-vulkan;
      inherit (jlink) segger-jlink segger-jlink-headless;
      claude-desktop = final.callPackage "${nixpkgs-claude-desktop}/pkgs/by-name/cl/claude-desktop/package.nix" { };
      # Upstream AppImage: the nixpkgs build takes hours and crashes once the
      # Bambu network plugin loads, while the AppImage ships the libraries the plugin expects
      bambu-studio = prev.appimageTools.wrapType2 rec {
        pname = "bambu-studio";
        version = "02.09.02.65";
        src = prev.fetchurl {
          url = "https://github.com/bambulab/BambuStudio/releases/download/v${version}/BambuStudio_ubuntu24.04-v${version}-20261208142859.AppImage";
          hash = "sha256-epT+1ehRFX3W7BiHenZX3W1kByhMWSc20xRFVe1bwEw=";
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
      # Parakeet speech recognition for dictation, not in nixpkgs. Only the CLI, so no server or network code
      parakeet-cpp = prev.stdenv.mkDerivation (finalAttrs: {
        pname = "parakeet-cpp";
        version = "0.6.1";
        src = prev.fetchFromGitHub {
          owner = "mudler";
          repo = "parakeet.cpp";
          tag = "v${finalAttrs.version}";
          fetchSubmodules = true;
          hash = "sha256-lo1jyMjSXtEUIz6lRflBHM7x8wgDQgwag3UdpHUVSEI=";
        };
        nativeBuildInputs = [ prev.cmake ];
        # Upstream patches ggml at configure time only inside a git checkout, which the fetched source is not
        postPatch = ''
          for p in third_party/ggml-patches/*.patch; do patch -d third_party/ggml -p1 < "$p"; done
        '';
        cmakeFlags = [
          "-DPARAKEET_BUILD_SERVER=OFF"
          "-DPARAKEET_WITH_CED=OFF"
          "-DPARAKEET_WITH_VOICEDETECT=OFF"
          "-DBUILD_SHARED_LIBS=OFF"
          # ggml turns its x86 defaults off when SOURCE_DATE_EPOCH is set, as it is in every Nix build
          "-DGGML_NATIVE=OFF"
          "-DGGML_SSE42=ON"
          "-DGGML_AVX=ON"
          "-DGGML_AVX2=ON"
          "-DGGML_FMA=ON"
          "-DGGML_F16C=ON"
          "-DGGML_BMI2=ON"
        ];
        installPhase = ''
          runHook preInstall
          install -Dm755 examples/cli/parakeet-cli -t $out/bin
          runHook postInstall
        '';
      });
    })
  ];

  system.stateVersion = "25.11";
}
