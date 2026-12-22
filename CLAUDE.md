# NixOS configuration

`flake.nix` builds the `mist` system from `configuration.nix`,
`hardware-configuration.nix` and `apparmor.nix`. A broken config
means a broken boot or lost data, so work through this before every change and
every recommendation.

Apart from these files and `flake.lock`, the repo is live dotfiles, read from
`~/.config` directly: no rebuild, no Home Manager. `agents/AGENTS.md` is linked
into `~/.claude/CLAUDE.md`, and `agents/skills/` into `~/.claude/skills`. Editing
either shared source shows up as a change in this repo.

## Before changing anything

- Read `flake.nix`, every local module it lists, and any local file those
  import.
- Verify each option and package attribute at https://search.nixos.org.
- Confirm a change to boot, disks, login, networking or security with me before
  writing. Make any other `.nix` edit I ask for directly, because it does
  nothing until I run `rebuild`.

## After changing anything

- Run `nixos-rebuild dry-build --flake ~/.config#mist` and fix what it reports.
- Ask me to run `rebuild`, my alias for
  `sudo nixos-rebuild switch --flake ~/.config#mist`.
- Offer `sudo nixos-rebuild test --flake ~/.config#mist` to trial a risky
  change without making it the boot default, and say that the previous
  generation is in the systemd-boot menu.
- Say when a change needs a reboot. Confirm the live system matches the config
  once it is applied.

## Constraints

- `hardware-configuration.nix` is machine generated and machine specific. Never
  edit it by hand or copy it between machines.
- Declarative only. No imperative one-off changes through the shell.
- Flat, readable `configuration.nix` entries beat nested modules. Split a
  section out only once its size justifies it.
- No usernames or machine-specific values in shared modules.
- The repo is public, and `.gitignore` denies by default. Tracking a new file
  needs an allow line.

## Documentation

- NixOS manual: https://nixos.org/manual/nixos/stable/
- Options: https://search.nixos.org/options
- Packages: https://search.nixos.org/packages
- Wiki: https://wiki.nixos.org
- Niri: https://niri-wm.github.io/niri/
- Neovim: https://neovim.io/doc/user/
- OBS: https://obsproject.com/kb
