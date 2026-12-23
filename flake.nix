{
  description = "Mist - A minimal NixOS based workstation";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-master.url = "github:NixOS/nixpkgs/master";
    # Temporary fix: openscad-unstable 2026.11-RC1 segfaults in its preview tests, so stay on the
    # 2026-07-20 snapshot. Drop this once nixos-unstable builds openscad-unstable
    nixpkgs-openscad.url = "github:NixOS/nixpkgs/04906337b6d53e8bb0eaf0470ae9f070a4d4eb55";
    # Temporary fix: curl 8.23 refuses the J-Link download because fetchurl resumes a licence POST,
    # so stay on a revision with curl 8.22. Drop this once nixos-unstable can fetch segger-jlink
    nixpkgs-jlink.url = "github:NixOS/nixpkgs/6510408d147d8c5e6d76043e899e9251756f6a75";
    battui = {
      url = "github:siliconwitch/battui";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    launtui = {
      url = "github:siliconwitch/launtui";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Temporary fix: scry needs Go 1.27.5 and nixos-unstable has 1.27.4, so it builds with its own nixpkgs.
    # Add inputs.nixpkgs.follows = "nixpkgs" back once nixos-unstable has Go 1.27.5
    scry.url = "github:siliconwitch/scry";
    superstack-cli = {
      url = "github:siliconwitchery/superstack-cli";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, nixpkgs-master, nixpkgs-jlink, nixpkgs-openscad, battui, launtui, scry, superstack-cli, ... }: {
    nixosConfigurations.mist = nixpkgs.lib.nixosSystem {
      specialArgs = { username = "raj"; inherit nixpkgs-master nixpkgs-jlink nixpkgs-openscad scry superstack-cli; };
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
