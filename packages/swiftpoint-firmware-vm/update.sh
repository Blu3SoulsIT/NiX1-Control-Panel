#!/usr/bin/env nix-shell
#!nix-shell -i bash -p curl jq
# Refreshes source.json from Swiftpoint's "latest stable" pointer.
set -euo pipefail

dir=$(dirname "$(realpath "$0")")
meta=$(curl -fsSL https://drivers.swiftpoint.com/pro/public/windows/X1Driver.json)

version=$(jq -r .version <<<"$meta")
url=$(jq -r .url <<<"$meta")
encoded=${url// /%20}

hash=$(nix --extra-experimental-features nix-command store prefetch-file --json \
  --name "swiftpoint-x1-control-panel-setup-$version.exe" "$encoded" | jq -r .hash)

jq -n --arg version "$version" --arg url "$url" --arg hash "$hash" \
  '{version: $version, url: $url, hash: $hash}' >"$dir/source.json"

echo "source.json -> $version ($hash)"