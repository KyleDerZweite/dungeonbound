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
output_dir=$(cd -- "$2" && pwd -P)
if git cat-file -e "$ref:src" 2>/dev/null; then
	staging=$(mktemp -d)
	trap 'rm -rf -- "$staging"' EXIT
	git archive "$ref" override.cfg ':(glob)src/**/*.gd' | tar -xf - -C "$staging"
	mv -- "$staging/src" "$staging/dbo"
	(
		cd -- "$staging"
		zip -q -r -X "$archive" override.cfg dbo
	)
	mv -f -- "$staging/$archive" "$output_dir/$archive"
else
	git archive --format=zip --output="$output_dir/$archive" "$ref" override.cfg ':(glob)dbo/**/*.gd'
fi
(
	cd -- "$2"
	sha256sum "$archive" > "$archive.sha256"
)
