#!/bin/sh
# Builds dist/Reel-<VERSION>.dmg to give to other people: the app signed
# with a Developer ID certificate under the hardened runtime, in a disk
# image that Apple has notarized, so it opens without a warning.
#
#   VERSION         the release, like 0.1.0
#   RELEASE_SIGN    the Developer ID Application certificate's SHA-1
#   NOTARY_PROFILE  the keychain profile notarytool signs in with; without
#                   it the image is signed but not notarized (to try out:
#                   Gatekeeper stops it on other people's Macs)
set -eu
cd "$(dirname "$0")/.."
version=${VERSION:?set VERSION, like 0.1.0}
version=${version#v}
sign=${RELEASE_SIGN:?set RELEASE_SIGN in local.mk to a Developer ID Application certificate (its SHA-1)}
echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "dist: VERSION is $version, not like 0.1.0" >&2; exit 1; }

# Apple silicon only: internal/mac reads callbacks' structs as arm64
# passes them.
export GOOS=darwin GOARCH=arm64
app=dist/Reel.app
dmg=dist/Reel-$version.dmg
mkdir -p dist
rm -f "$dmg" "$dmg.sha256"

# -trimpath: without it the binary is full of this machine's paths.
go build -trimpath -ldflags '-s -w' -o dist/reel ./cmd/reel
RELEASE=1 VERSION=$version SIGN=$sign ./scripts/make-app.sh dist/reel "$app"
codesign --verify --deep --strict "$app"

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Reel.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname Reel -srcfolder "$stage" -fs HFS+ -format UDZO "$dmg"
codesign --timestamp --sign "$sign" "$dmg"

if [ -n "${NOTARY_PROFILE:-}" ]; then
	# Says why in `xcrun notarytool log <id> --keychain-profile ...` when
	# Apple turns it down.
	xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait | tee dist/notary.log
	grep -q 'status: Accepted' dist/notary.log || { echo "dist: not notarized" >&2; exit 1; }
	xcrun stapler staple "$dmg"
	spctl --assess --type open --context context:primary-signature "$dmg"
else
	echo "dist: NOTARY_PROFILE isn't set: $dmg is signed but NOT notarized" >&2
fi
(cd dist && shasum -a 256 "Reel-$version.dmg" > "Reel-$version.dmg.sha256")
echo "$dmg"
