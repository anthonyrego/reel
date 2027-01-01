#!/bin/sh
# Builds build/Reel.app around build/reel and signs it, so the Screen
# Recording and Microphone permissions belong to the app and survive
# rebuilds.
#
# macOS keeps a permission against the app's designated requirement. An
# ad-hoc signature (the linker's default) makes that requirement the cdhash,
# which changes with every build, so every build would ask again; a
# certificate signature makes it "identifier + certificate leaf", which
# doesn't. SIGN is the certificate's SHA-1 (two certificates can share a name).
#
# RELEASE=1 signs it to be given to other people (scripts/dist.sh): the
# hardened runtime and a secure timestamp, which notarization needs, with
# the entitlements the mic and the camera need under it. VERSION overrides
# the version from git.
#
# Copied from an earlier project of the author's,
# plus the usage strings and signing.
set -eu
bin=${1:-build/reel}
app=${2:-build/Reel.app}
sign=${SIGN:?set SIGN to a codesigning identity (its SHA-1)}
bundle_id=${BUNDLE_ID:-com.anthonyrego.reel}
version=${VERSION:-$(git describe --always --dirty 2>/dev/null || echo dev)}
version=${version#v}
build=$version
icon=$(dirname "$0")/../assets/icon
if [ -n "${RELEASE:-}" ]; then
	# macOS compares builds by this one: a number that only goes up.
	build=$(git rev-list --count HEAD)
fi

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources/Licenses"
cp "$bin" "$app/Contents/MacOS/reel"

# SDL, the same copy the binary embeds, where it can be signed as ours
# (internal/platform's LoadSDL looks here first).
gunzip -c "$(go list -m -f '{{.Dir}}' github.com/Zyko0/go-sdl3)/bin/binsdl/assets/sdl_$(go env GOARCH).dylib.gz" \
	> "$app/Contents/Frameworks/libSDL3.dylib"
chmod 755 "$app/Contents/Frameworks/libSDL3.dylib"

# The licenses of everything in the binary: most ask to come along with it.
licenses="$app/Contents/Resources/Licenses"
cp LICENSE "$licenses/reel.txt"
cp internal/text/fonts/*-LICENSE.txt "$licenses/"
go list -deps -f '{{with .Module}}{{if not .Main}}{{.Path}} {{.Dir}}{{end}}{{end}}' ./cmd/reel | sort -u |
	while read -r mod dir; do
		[ -f "$dir/LICENSE" ] || continue
		cp "$dir/LICENSE" "$licenses/$(echo "$mod" | tr / -).txt"
	done
cp "$(go env GOROOT)/LICENSE" "$licenses/go.txt"
chmod 644 "$licenses"/*

icon_key=""
if [ -f "$icon/AppIcon.svg" ]; then
	# AppIcon.icns, each size drawn from the SVG (scaling a picture down
	# blurs it). Up to 32 px it's AppIcon-small, whose edges are on whole
	# pixels there.
	work=$(mktemp -d)
	set_dir=$work/AppIcon.iconset
	mkdir -p "$set_dir"
	draw() { # pixels, file name
		src=AppIcon
		[ "$1" -gt 32 ] || src=AppIcon-small
		sed "s/width=\"1024\" height=\"1024\"/width=\"$1\" height=\"$1\"/" "$icon/$src.svg" > "$work/icon.svg"
		sips -s format png "$work/icon.svg" --out "$set_dir/$2.png" >/dev/null
	}
	for s in 16 32 128 256 512; do
		draw $s "icon_${s}x${s}"
		draw $((s * 2)) "icon_${s}x${s}@2x"
	done
	iconutil -c icns "$set_dir" -o "$app/Contents/Resources/AppIcon.icns"
	rm -rf "$work"
	icon_key="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>Reel</string>
	<key>CFBundleDisplayName</key><string>Reel</string>
	<key>CFBundleIdentifier</key><string>$bundle_id</string>
	<key>CFBundleExecutable</key><string>reel</string>
	$icon_key
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$version</string>
	<key>CFBundleVersion</key><string>$build</string>
	<key>LSMinimumSystemVersion</key><string>15.0</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
	<key>NSHighResolutionCapable</key><true/>
	<key>NSSupportsAutomaticGraphicsSwitching</key><true/>
	<key>NSMicrophoneUsageDescription</key><string>Reel records your microphone so you can talk over a recording.</string>
	<key>NSCameraUsageDescription</key><string>Reel shows your camera in a bubble on screen, so you're in what you record.</string>
	<key>NSCameraUseContinuityCameraDeviceType</key><true/>
</dict>
</plist>
PLIST

# Inside out: the library first, then the app around it.
if [ -n "${RELEASE:-}" ]; then
	codesign --force --options runtime --timestamp --sign "$sign" "$app/Contents/Frameworks/libSDL3.dylib"
	codesign --force --options runtime --timestamp --sign "$sign" --identifier "$bundle_id" \
		--entitlements "$(dirname "$0")/reel.entitlements" "$app"
else
	# No hardened runtime for dev builds: an ad-hoc signature has no team
	# for it to match the library against.
	codesign --force --sign "$sign" "$app/Contents/Frameworks/libSDL3.dylib"
	codesign --force --sign "$sign" --identifier "$bundle_id" "$app"
fi
# Finder and the Dock cache icons by bundle; a newer mtime makes them look again.
touch "$app"
echo "$app"
