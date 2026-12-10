#!/usr/bin/env bash
set -euo pipefail

tag=${1:-}
if [[ $# != 2 || ! $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
	printf 'Usage: %s vX.Y.Z OUTPUT_DIR\n' "$0" >&2
	exit 1
fi

ref=$(git rev-parse --verify "refs/tags/$tag^{commit}")
archive="dungeonbound-overlay-$tag.zip"
mkdir -p -- "$2"
git archive --format=zip --output="$2/$archive" "$ref" override.cfg ':(glob)dbo/**/*.gd'
(
	cd -- "$2"
	sha256sum "$archive" > "$archive.sha256"
)
