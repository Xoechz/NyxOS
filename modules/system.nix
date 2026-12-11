{ inputs, ... }: {
  flake-file.inputs = {
    # Last nixpkgs first-parent revision before #580394 brought in Linux headers
    # 7.3, whose arm64 __u128 types break the RPi 6.18 resolve_btfids build.
    nixpkgs-rpi-kernel.url = "github:NixOS/nixpkgs/98d5e8a5c13ec5de0d5a4d569f61a5e0480177c9";
    nixos-hardware = {
      # sorki/nixos-hardware @ srk/pi4audio fixes the audio-on-overlay to target
      # <&sound> instead of the stale <&audio> (kernel 6.18 renamed the node),
      # which otherwise breaks the device-tree build. TODO: drop back to
      # github:NixOS/nixos-hardware/master once this lands upstream (PR #1985).
      url = "github:sorki/nixos-hardware/srk/pi4audio";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  # System Module grub: configure GRUB EFI bootloader with a UEFI firmware entry
  flake.modules.nixos.grub = { lib, ... }: {
    boot.loader.efi.canTouchEfiVariables = true;

    boot.loader.grub = {
      enable = true;
      efiSupport = true;
      device = lib.mkDefault "nodev";
      useOSProber = lib.mkDefault false;
      extraEntries = lib.mkDefault ''
        menuentry "UEFI Firmware Settings" --class efi {
          fwsetup
        }
      '';
    };
  };

  # System Module basic-system: set timezone to Vienna, enable all firmware, fwupd, fstrim, and NTFS support
  flake.modules.nixos.basic-system = { ... }: {
    time.timeZone = "Europe/Vienna";

    hardware.enableAllFirmware = true;
    hardware.enableAllHardware = true;

    services.fwupd.enable = true;
    services.fstrim.enable = true;
    services.envfs.enable = true;

    boot.supportedFilesystems = [
      "ntfs"
    ];
  };

  # System Module pi4-system: set timezone to Vienna, enable all firmware, fstrim and raspberry pi support
  flake.modules.nixos.pi4-system = { lib, pkgs, ... }: {
    imports = [
      inputs.nixos-hardware.nixosModules.raspberry-pi-4
    ];

    boot.kernelPackages =
      let
        kernelPkgs = inputs.nixpkgs-rpi-kernel.legacyPackages.${pkgs.stdenv.hostPlatform.system};
      in
      kernelPkgs.linuxPackagesFor (kernelPkgs.callPackage
        (inputs.nixos-hardware + "/raspberry-pi/common/kernel.nix")
        { rpiVersion = 4; });

    time.timeZone = "Europe/Vienna";

    hardware.enableAllFirmware = true;
    hardware.enableAllHardware = lib.mkForce false;

    services.fstrim.enable = true;
    services.envfs.enable = true;

    hardware.raspberry-pi.firmware = {
      enable = true;
      uboot.enable = true;
    };

    # The downstream RPi kernel does not build the ZFS module
    boot.supportedFilesystems.zfs = lib.mkForce false;
  };

  # System Module swap: configure zram swap and an encrypted swapfile sized via the swapSize specialArg (in GB)
  flake.modules.nixos.swap = { swapSize, lib, ... }: {
    zramSwap.enable = true;
    swapDevices = [{
      device = "/var/lib/swapfile";
      size = swapSize * 1024; # GB
      randomEncryption.enable = true;
    }];

    # Hibernation is impossible with random encryption — the swap UUID changes each boot.
    # Disabling this prevents systemd-hibernate-resume from timing out on a stale UUID.
    boot.resumeDevice = lib.mkDefault "";
  };

  # System Module brightness-control: install DDC/I2C tooling and enable access to external monitor brightness controls
  flake.modules.nixos.brightness-control = { pkgs, ... }: {
    environment.systemPackages = with pkgs; [
      ddcutil
      i2c-tools
    ];

    hardware.i2c.enable = true;
  };

  # System Module bluetooth: enable Bluetooth, power on at boot, and enable experimental features for battery reporting
  flake.modules.nixos.bluetooth = { lib, ... }: {
    # enables support for Bluetooth
    hardware.bluetooth.enable = true;
    # powers up the default Bluetooth controller on boot
    hardware.bluetooth.powerOnBoot = lib.mkDefault true;
    # allow reading device charge
    hardware.bluetooth.settings = {
      General = {
        Experimental = true;
      };
    };
  };

  # System Module printing: enable CUPS with the HP HPLIP driver and SANE scanning support
  flake.modules.nixos.printing = { pkgs-stable, ... }:
    let
      # Stable HPLIP lacks the backend metadata required by the newer SANE module.
      hplipWithPlugin = pkgs-stable.hplipWithPlugin.overrideAttrs (old: {
        passthru = {
          saneBackendNames = [ "hpaio" ];
        } // (old.passthru or { });
      });
    in
    {
      services.printing = {
        enable = true;
        drivers = [ hplipWithPlugin ];
      };

      hardware.sane = {
        enable = true;
        extraBackends = [ hplipWithPlugin ];
      };

      environment.systemPackages = [ hplipWithPlugin ];
    };

  # System Module sound: enable PipeWire with ALSA and PulseAudio compatibility, rtkit, and media control tools
  flake.modules.nixos.sound = { pkgs, users, ... }: {
    security.rtkit.enable = true;

    services = {
      geoclue2.enable = true;

      pulseaudio.enable = false;
      pipewire = {
        enable = true;
        alsa.enable = true;
        alsa.support32Bit = true;
        pulse.enable = true;
        wireplumber.enable = true;
      };
    };

    users.extraGroups.audio.members = users;

    environment.systemPackages = with pkgs; [
      playerctl
      pavucontrol
      pulseaudio
    ];
  };

  # System Module cpu-intel: enable Intel CPU microcode updates and install PowerTOP
  flake.modules.nixos.cpu-intel = { pkgs, ... }: {
    hardware.cpu.intel.updateMicrocode = true;

    environment.systemPackages = with pkgs; [
      powertop
    ];
  };

  # System Module cpu-amd: enable AMD CPU microcode updates
  flake.modules.nixos.cpu-amd = { ... }: {
    hardware.cpu.amd.updateMicrocode = true;
  };

  # System Module gpu-nvidia: enable NVIDIA proprietary drivers with modesetting and 32-bit graphics support
  flake.modules.nixos.gpu-nvidia = { pkgs, config, ... }: {
    environment.systemPackages = with pkgs; [
      btop-cuda
      nvtop
    ];

    # Load nvidia driver for Xorg and Wayland
    services.xserver.videoDrivers = [ "nvidia" ];

    hardware = {
      nvidia = {
        modesetting.enable = true;
        open = false;
        nvidiaSettings = false;
        package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
      };
      graphics = {
        enable = true;
        enable32Bit = true;
      };
    };
  };

  # System Module gpu-amd: enable AMDGPU driver with ROCm/OpenCL support, GPU frequency boosting, and 32-bit graphics
  flake.modules.nixos.gpu-amd = { pkgs, ... }: {
    environment.systemPackages = with pkgs; [
      btop-rocm
    ];

    boot.initrd.kernelModules = [ "amdgpu" ];
    services.xserver.videoDrivers = [ "amdgpu" ];
    boot.kernelModules = [ "amdgpu" ];

    systemd.tmpfiles.rules = [
      "L+    /opt/rocm/hip   -    -    -     -    ${pkgs.rocmPackages.clr}"
    ];

    hardware = {
      amdgpu = {
        initrd.enable = true;
        opencl.enable = true;
      };
      graphics = {
        enable = true;
        enable32Bit = true;
      };
    };

    # Enable GPU frequency boosting
    boot.extraModprobeConfig = ''
      options amdgpu gpu_sched_hw_submission=2
      options amdgpu ppfeature_mask=0xffffffff
    '';
  };
}
