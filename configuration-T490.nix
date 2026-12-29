# T490 host configuration
#
# Goal:
# - Keep T490 machine-specific hardware/boot/LUKS settings from the live config
# - Reuse shared modules so T570 and T490 stay logically identical

{ pkgs, ... }:

{
  imports = [
    ./hosts/T490/hardware-configuration.nix
    ./modules/common.nix
    ./modules/gnome_light.nix
    ./modules/desktop.nix
    ./modules/hardware.nix
    ./modules/gaming.nix
    ./modules/fingerprint.nix
    # ./modules/prost/prost.nix
  ];

  # Host-specific identity
  networking.hostName = "T490";

  # Keep live bootloader setup
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Keep live swap LUKS device mapping
  boot.initrd.luks.devices."luks-671dcbe4-0366-424b-a845-39f398735638".device = "/dev/disk/by-uuid/671dcbe4-0366-424b-a845-39f398735638";

  system.stateVersion = "26.05";
}
