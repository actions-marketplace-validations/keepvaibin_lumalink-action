#!/usr/bin/env bash
# Installs LumaLink and fetches the Nebula mod SDK, unless the cache already restored them.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

root="$HOME/.local/share/lumalink-ci"
dir="$root/$LL_TAG-$LL_ARCH"

if [[ ! -f "$dir/.complete" ]]; then
  asset="LumaLink-Setup-linux-$LL_ARCH"
  tmp=$(mktemp -d "$RUNNER_TEMP/lumalink-setup.XXXXXX")
  trap 'rm -rf -- "$tmp"' EXIT
  download keepvaibin/lumalink "$LL_TAG" "$asset" "$tmp/$asset"
  chmod +x "$tmp/$asset"
  rm -rf -- "$dir"
  # Setup's own records go to the temporary folder, not the runner's home.
  LUMALINK_DATA="$tmp/data" XDG_DATA_HOME="$tmp/share" XDG_CONFIG_HOME="$tmp/config" \
    "$tmp/$asset" --silent --folder "$dir" --no-path --no-menu --no-update-check
  # A runner uses the command line only, so the window, the editor extension and Setup's copy are not cached.
  rm -rf -- "$dir/LumaLink-Setup" "$dir/lumalink-gui" "$dir/editors"
  touch "$dir/.complete"
fi

if [[ -n "${LL_SDK_VERSION:-}" ]]; then
  asset="Nebula-$LL_SDK_VERSION-ModSDK.zip"
  zip="$root/nebula-sdk/$LL_SDK_VERSION/$asset"
  if [[ ! -f "$zip" ]]; then
    mkdir -p -- "$(dirname -- "$zip")"
    download keepvaibin/nebula "v$LL_SDK_VERSION" "$asset" "$zip"
  fi
fi

LUMALINK_NO_UPDATE_CHECK=1 "$dir/lumalink" --version
