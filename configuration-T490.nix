# T490 host configuration
#
# Goal:
# - Keep T490 machine-specific hardware/boot/LUKS settings from the live config
# - Reuse shared modules so T570 and T490 stay logically identical

{ pkgs, ... }:

{
  imports = [
    /etc/nixos/hosts/T490/hardware-configuration.nix
    /etc/nixos/modules/common.nix
    /etc/nixos/modules/gnome_light.nix
    /etc/nixos/modules/desktop.nix
    /etc/nixos/modules/hardware.nix
    /etc/nixos/modules/gaming.nix
    # /etc/nixos/modules/prost/prost.nix
    <home-manager/nixos>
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
