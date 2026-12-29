# NixOS Config

Multi-host NixOS configuration using flakes and Home Manager.

The NixOS and Home Manager inputs are pinned in `flake.lock`. To update their
locked revisions within the configured release branches, run `nix flake update`.

### Setting Up a New Host

For a new machine:
1. Generate hardware config: `sudo nixos-generate-config --show-hardware-config > hosts/NEWHOST/hardware-configuration.nix`
2. Create `configuration-NEWHOST.nix` based on an existing config
3. Add bootloader and LUKS values as needed
4. Add a `configuration-<HOSTNAME>.nix` and a matching output in `flake.nix`


## Onboarding

These steps clone this repo into `/etc/nixos` and apply the `configuration-STEAM.nix` configuration. They can be used for any host.

```bash
# optional: backup any existing config
sudo mv /etc/nixos /etc/nixos.bak || true

# as root, clone using a temporary nix-shell with git
sudo -i
nix-shell -p git --run 'git clone https://github.com/khaffner/nixos-config /etc/nixos'

# make the user able to edit files without sudo
chown -R kevin /etc/nixos

# apply the matching host configuration (runs as root)
env NIX_CONFIG="experimental-features = nix-command flakes" \
  nixos-rebuild switch --flake "/etc/nixos#$(hostname)"
```

Notes:
- Cloning into `/etc/nixos` will replace any existing system configuration; keep the backup if unsure.
- `nixos-rebuild` must be run as root.

## Making Changes

Edit files, then apply the active host:

```bash
sudo nixos-rebuild switch --flake "/etc/nixos#$(hostname)"
```

Or run `./pull-rebuild-upgrade.sh` to pull changes and rebuild.

`system.stateVersion` and Home Manager's `home.stateVersion` are compatibility
settings; leave them at their existing values when updating the flake inputs.

## Structure

- `modules/` - Shared config modules
- `home/` - Home Manager user config
- See file comments for what each module provides