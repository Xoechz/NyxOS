# The system config base for NixPi
{ inputs, ... }:
let system = "aarch64-linux"; in {
  flake.nixosConfigurations.NixPi = inputs.nixpkgs.lib.nixosSystem {
    inherit system;
    specialArgs = {
      inherit system;
      lanDomain = "bruckner-domain.net";
      pkgs-stable = import inputs.nixpkgs-stable {
        inherit system;
        config.allowUnfree = true;
      };
      swapSize = 8; # GB
      users = [ "elias" ];
    };
    modules = [
      inputs.self.modules.nixos.nixPi
      inputs.home-manager.nixosModules.home-manager
    ];
  };

  flake.modules.nixos.nixPi = { lib, modulesPath, ... }: {
    imports = with inputs.self.modules.nixos; [
      # bezboard.nix
      bezboard
      # desktop.nix
      language-en
      # network.nix
      blocky
      cloudflared
      firewall-server
      lan-acme
      ssh
      # nix.nix
      distributed-build-client
      home-manager
      # system.nix
      pi4-system
      swap
      # terminal.nix
      zsh
      # users.nix
      elias
      # utilities.nix
      cli-utilities-minimal
    ] ++ [
      (modulesPath + "/installer/scan/not-detected.nix")
    ];

    home-manager = {
      extraSpecialArgs = {
        pkgs-stable = import inputs.nixpkgs-stable {
          inherit system;
          config.allowUnfree = true;
        };
        showBattery = false; # Battery in the system tray (not needed for a server)
      };
      users.elias = {
        imports = with inputs.self.modules.homeManager; [
          # shellScripts.nix
          shell-scripts
          # users.nix
          elias
          # utilities.nix
          git
        ];

        home.stateVersion = "24.05";
      };
    };

    hardware.raspberry-pi.firmware = {
      enable = true;
      uboot.enable = true;
    };

    # mkDefault so the sd-image builder (by-label NIXOS_SD) overrides this
    # by-UUID mount when composing a bootable SD image.
    fileSystems."/" = lib.mkDefault {
      device = "/dev/disk/by-uuid/44444444-4444-4444-8888-888888888888";
      fsType = "ext4";
    };

    networking = {
      useDHCP = lib.mkDefault true;
      hostName = "NixPi";
      networkmanager.enable = true;
    };

    nixpkgs.hostPlatform = system;
    system.stateVersion = "25.11";
  };
}
