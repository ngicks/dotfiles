#!/usr/bin/env bash

set -e

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

# The pathspec keeps whatever else is staged or modified out of the commit.
commit_lockfiles() {
  local paths=(nix-craft/flake.lock config/nvim/nvim-pack-lock.json)
  if [[ -z "$(git -C "$dir" status --porcelain -- "${paths[@]}")" ]]; then
    return 0
  fi
  git -C "$dir" add -- "${paths[@]}" &&
    git -C "$dir" commit -m "👷: up" -- "${paths[@]}"
}

pushd "$dir"
  echo ""
  echo "system package manager update"
  echo ""
  ./scripts/homeenv/system-package-manager-update.sh
  echo ""
  echo "nix flake update"
  echo ""
  pushd ./nix-craft/
    nix flake update
  popd
  echo ""
  echo "nix switching"
  echo ""
  ./scripts/homeenv/nix-run-home-manager.sh

  echo ""
  echo "mise up"
  echo ""
  ./scripts/homeenv/mise-up.sh

  # in case mise up creates new changes.
  ./scripts/homeenv/nix-run-home-manager.sh

  echo ""
  echo "nvim plugin update"
  echo ""
  ./scripts/homeenv/nvim-pack-update.sh

  # switch for updated nvim config
  ./scripts/homeenv/nix-run-home-manager.sh

  echo ""
  echo "commit flake.lock and nvim-pack-lock.json"
  echo ""
  # Committed here, not at the very end: the switch above has just applied
  # both lockfiles, and a failure in the steps below should not leave them
  # uncommitted.
  commit_lockfiles

  # sometimes missing some clis?
  ./scripts/homeenv/mise-install-f-if-missing.sh

  echo ""
  echo "generate shell completions"
  echo ""
  ./scripts/homeenv/generate-completions.sh
popd
