#!/usr/bin/env nix-shell
#!nix-shell -i bash -p curl jq
# Points source.json at Swiftpoint's latest stable Linux release.
set -euo pipefail
 
dir=$(dirname "$(realpath "$0")")
file="$dir/source.json"
 
meta=$(curl -fsSL https://drivers.swiftpoint.com/pro/public/linux/X1Driver.json)
version=$(jq -er .version <<<"$meta")
url=$(jq -er '.url | gsub(" "; "%20")' <<<"$meta")
 
old=none
if [ -f "$file" ]; then
  old=$(jq -r .version "$file")
  if [ "$(jq -r .url "$file")" = "$url" ]; then
    echo "Already up to date: $version"
    exit 0
  fi
fi
 
hash=$(nix --extra-experimental-features nix-command store prefetch-file --json \
  --name "swiftpoint-x1-control-panel-$version.tar.xz" "$url" | jq -er .hash)
 
new=$(jq -n --arg version "$version" --arg url "$url" --arg hash "$hash" \
  '{version: $version, url: $url, hash: $hash}')
printf '%s\n' "$new" >"$file"
 
echo "Updated: $old -> $version"
