#!/usr/bin/env bash
set -u

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$repo_root"

run_git_pull() {
  if command -v git >/dev/null 2>&1; then
    echo "Pulling latest changes..."
    git pull --ff-only
    return $?
  fi

  if ! command -v nix >/dev/null 2>&1; then
    echo "Error: neither git nor nix is installed. Install one of them first." >&2
    exit 1
  fi

  echo "git is not installed; using nix-shell to run git pull..."
  nix-shell -p git --run "git -C '$repo_root' pull --ff-only"
}

choose_config_file() {
  local host_name="${1:-$(hostname 2>/dev/null || uname -n 2>/dev/null || echo unknown)}"
  local default_candidate="configuration-${host_name}.nix"
  local -a configs=(configuration-*.nix)

  if [[ -f "$default_candidate" ]]; then
    printf '%s\n' "$default_candidate"
    return 0
  fi

  if [[ ${#configs[@]} -eq 0 ]]; then
    echo "No configuration files found in $repo_root" >&2
    exit 1
  fi

  echo "No configuration file found for hostname '$host_name'."
  echo "Available configuration files:"
  for cfg in "${configs[@]}"; do
    printf '  - %s\n' "$cfg"
  done

  local choice
  while true; do
    read -rp "Which configuration file should be used? [${configs[0]}]: " choice
    choice="${choice:-${configs[0]}}"
    if [[ -f "$choice" ]]; then
      printf '%s\n' "$choice"
      return 0
    fi
    echo "File not found: $choice"
  done
}

main() {
  run_git_pull || exit 1

  local host_name
  host_name="$(hostname 2>/dev/null || uname -n 2>/dev/null || echo unknown)"
  local config_name
  config_name="$(choose_config_file "$host_name")"
  local flake_host="${config_name#configuration-}"
  flake_host="${flake_host%.nix}"

  echo "Using flake configuration: $flake_host"
  sudo env NIX_CONFIG="experimental-features = nix-command flakes" \
    nixos-rebuild switch --flake "$repo_root#$flake_host"
}

main "$@"
