#!/bin/sh
# Publishes a release on GitHub: checks what's being released, builds and
# notarizes it (scripts/dist.sh), then creates the release with its tag on
# the commit and the disk image attached. Needs `gh auth login`.
set -eu
cd "$(dirname "$0")/.."
version=${VERSION:?set VERSION, like 0.1.0}
version=${version#v}
tag=v$version
fail() { echo "release: $1" >&2; exit 1; }

: "${NOTARY_PROFILE:?set NOTARY_PROFILE in local.mk: only notarized builds are released}"
gh auth status >/dev/null 2>&1 || fail "not signed in to GitHub: run gh auth login"
[ -z "$(git status --porcelain)" ] || fail "uncommitted changes"
git fetch --quiet --tags origin main
commit=$(git rev-parse HEAD)
git merge-base --is-ancestor "$commit" origin/main || fail "HEAD isn't on origin/main: push it first"
[ -z "$(git tag -l "$tag")" ] || fail "$tag already exists"

./scripts/check-shaders.sh
go vet ./...
go test ./...
./scripts/dist.sh

gh release create "$tag" --target "$commit" --title "Reel $version" --generate-notes \
	"dist/Reel-$version.dmg" "dist/Reel-$version.dmg.sha256"
