#!/bin/sh
# Fetches the two libraries at pinned commits into lib/ (not kept in the repository). Stops if a fetched tree is not the
# pinned commit.
set -eu
fetch() {
  dir=$1 url=$2 tag=$3 commit=$4
  rm -rf "lib/$dir"
  git clone -q --depth 1 --branch "$tag" "$url" "lib/$dir"
  [ "$(git -C "lib/$dir" rev-parse HEAD)" = "$commit" ] || { echo "lib/$dir is not $commit" >&2; exit 1; }
}
mkdir -p lib
fetch openzeppelin-contracts https://github.com/OpenZeppelin/openzeppelin-contracts v5.7.0 cab19933c33c2ad1d4c7a84864a3601dddfd16f3
fetch forge-std https://github.com/foundry-rs/forge-std v1.17.0 f3dae6e6ee381f25eb6a246f7da9b85c91a68219
