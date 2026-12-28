{
  description = "Mist - A minimal NixOS based workstation";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-master.url = "github:NixOS/nixpkgs/master";
    # Temporary fix: curl 8.23 refuses the J-Link download because fetchurl resumes a licence POST,
    # so stay on a revision with curl 8.22. Drop this once nixos-unstable can fetch segger-jlink
    nixpkgs-jlink.url = "github:NixOS/nixpkgs/6510408d147d8c5e6d76043e899e9251756f6a75";
    # Temporary fix: claude-desktop is not in nixpkgs yet, so take the package from its pull request.
    # Drop this once https://github.com/NixOS/nixpkgs/pull/587988 reaches nixos-unstable
    nixpkgs-claude-desktop = {
      url = "github:NixOS/nixpkgs/a462a6ecaf8484f88ba48f35dda91a71a96e19ce";
      flake = false;
    };
    battui = {
      url = "github:siliconwitch/battui";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    launtui = {
      url = "github:siliconwitch/launtui";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    scry = {
      url = "github:siliconwitch/scry";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    superstack-cli = {
      url = "github:siliconwitchery/superstack-cli";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, nixpkgs-master, nixpkgs-jlink, nixpkgs-claude-desktop, battui, launtui, scry, superstack-cli, ... }: {
    nixosConfigurations.mist = nixpkgs.lib.nixosSystem {
      specialArgs = { username = "raj"; inherit nixpkgs-master nixpkgs-jlink nixpkgs-claude-desktop scry superstack-cli; };
      modules = [
        ./configuration.nix
        ./hardware-configuration.nix
        ./apparmor.nix
        battui.nixosModules.default
        launtui.nixosModules.default
      ];
    };
  };
}
