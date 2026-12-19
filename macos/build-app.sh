#!/bin/bash
set -euo pipefail

usage() {
    cat <<'HELP'
Usage: macos/build-app.sh {local|release} VERSION BUILD_NUMBER

Builds the universal macOS app and a disk image from the Swift package.
VERSION is X.Y.Z. BUILD_NUMBER is a positive, increasing integer.

Release builds also notarize the DMG and create an update ZIP, detached signature,
and signed appcast.
Required release environment variables:
  DEATHLY_SIGNING_IDENTITY   Developer ID Application certificate name
  DEATHLY_PROVISIONING_PROFILE   Path to the Developer ID provisioning profile
  DEATHLY_NOTARY_PROFILE   Stored notarytool Keychain profile name
  DEATHLY_SPARKLE_PUBLIC_KEY   Base64 EdDSA public key from generate_keys -p
  DEATHLY_ZIG              path to Zig 0.13.0 (optional for manual-only local builds)
Optional:
  DEATHLY_SPARKLE_ACCOUNT   Sparkle signing Keychain account (default: deathlylauncher)
HELP
}

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

if [[ "$#" == 1 && "$1" == "--help" ]]; then
    usage
    exit 0
fi

if [[ "$#" != 3 ]]; then
    usage >&2
    exit 2
fi

mode="$1"
version="$2"
build_number="$3"
[[ "$mode" == local || "$mode" == release ]] || fail "Choose local or release."
[[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || fail "Use X.Y.Z for the version."
[[ "$build_number" =~ ^[1-9][0-9]*$ ]] || fail "Use a positive integer for the build number."
[[ "$(uname -s)" == Darwin ]] || fail "Packaging requires macOS and Xcode."

package_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(dirname "$package_dir")"
scratch_dir="$package_dir/.build"
output_root="$package_dir/dist"
output="$output_root/$mode-v$version-$build_number"
repo_url="https://github.com/YurrAWizaard/DeathlyLauncher"
bundle_id="com.deathlylauncher.macos"
archive_name="DeathlyLauncher-macOS.zip"
feed_name="DeathlyLauncher-macOS.xml"

[[ ! -e "$output" ]] || fail "Output already exists at $output."
sign_options=(--force --sign - --timestamp=none)
if [[ "$mode" == release ]]; then
    : "${DEATHLY_ZIG:?Set the Zig 0.13.0 executable path for quick sign-in.}"
    : "${DEATHLY_SIGNING_IDENTITY:?Set the Developer ID Application certificate name.}"
    : "${DEATHLY_PROVISIONING_PROFILE:?Set the Developer ID provisioning profile path.}"
    : "${DEATHLY_NOTARY_PROFILE:?Set the notarytool Keychain profile name.}"
    : "${DEATHLY_SPARKLE_PUBLIC_KEY:?Set the Sparkle EdDSA public key.}"
    [[ "$DEATHLY_SIGNING_IDENTITY" == "Developer ID Application: "* ]] || fail "Use a Developer ID Application certificate."
    [[ -f "$DEATHLY_PROVISIONING_PROFILE" ]] || fail "Provisioning profile file not found."
    [[ "$DEATHLY_SPARKLE_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]] || fail "Use the Base64 EdDSA public key."
    sign_options=(--force --sign "$DEATHLY_SIGNING_IDENTITY" --timestamp --options runtime)
fi

mkdir -p "$output_root"
work_dir="$(mktemp -d "$output_root/.packaging.XXXXXXXX")"
trap 'rm -rf "$work_dir"' EXIT
artifact_dir="$work_dir/artifacts"
app="$artifact_dir/DeathlyLauncher.app"
contents="$app/Contents"
resources="$contents/Resources"
info="$contents/Info.plist"
executable="$contents/MacOS/DeathlyLauncher"
framework="$contents/Frameworks/Sparkle.framework"
mkdir -p "$contents/MacOS" "$contents/Frameworks" "$resources"

build_args=(--package-path "$package_dir" --scratch-path "$scratch_dir" --configuration release
    --arch arm64 --arch x86_64 --product DeathlyLauncher)
xcrun swift build "${build_args[@]}"
bin_dir="$(xcrun swift build "${build_args[@]}" --show-bin-path)"
install -m 755 "$bin_dir/DeathlyLauncher" "$executable"
xcrun lipo "$executable" -verify_arch arm64 x86_64
xcrun otool -L "$executable" | awk '/@rpath\/Sparkle.framework\// { found = 1 } END { exit !found }' ||
    fail "Executable does not link to Sparkle through @rpath."
xcrun otool -l "$executable" | awk '/path @executable_path\/\.\.\/Frameworks / { found = 1 } END { exit !found }' ||
    fail "Executable is missing the app's Frameworks runpath."

sparkle_dir="$scratch_dir/artifacts/sparkle/Sparkle"
sparkle_framework="$sparkle_dir/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
[[ -d "$sparkle_framework" ]] || fail "Universal Sparkle framework not found in the resolved SwiftPM artifact."
ditto "$sparkle_framework" "$framework"
xcrun lipo "$framework/Sparkle" -verify_arch arm64 x86_64

cp "$package_dir/Packaging/Info.plist" "$info"
plutil -replace CFBundleShortVersionString -string "$version" "$info"
plutil -replace CFBundleVersion -string "$build_number" "$info"
if [[ "$mode" == local ]]; then
    plutil -insert DLUseLocalDeviceKeychain -bool YES "$info"
fi
if [[ -n "${DEATHLY_ZIG:-}" ]]; then
    [[ "$("$DEATHLY_ZIG" version)" == "0.13.0" ]] || fail "Quick sign-in requires Zig 0.13.0."
    helper="$resources/WizardLogin.exe"
    "$DEATHLY_ZIG" cc -target x86_64-windows-gnu -Os -s -Wall -Wextra -Werror \
        "$package_dir/Tools/WizardLogin.c" -luser32 -o "$helper"
    digest="$(shasum -a 256 "$helper" | awk '{print $1}')"
    [[ -s "$helper" && "$digest" =~ ^[0-9a-f]{64}$ ]] || fail "Quick sign-in helper is missing or invalid."
    plutil -insert DLWizardLoginSHA256 -string "$digest" "$info"
else
    printf 'Building a manual sign-in only app (DEATHLY_ZIG is unset).\n'
fi
cp "$repo_dir/Assets/DeathlyLogo.png" "$resources/DeathlyLogo.png"
iconset="$work_dir/DeathlyLauncher.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$resources/DeathlyLogo.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina_size=$((size * 2))
    sips -z "$retina_size" "$retina_size" "$resources/DeathlyLogo.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
xcrun iconutil -c icns -o "$resources/DeathlyLauncher.icns" "$iconset"

app_sign_options=()
if [[ "$mode" == release ]]; then
    sparkle_account="${DEATHLY_SPARKLE_ACCOUNT:-deathlylauncher}"
    generate_keys="$sparkle_dir/bin/generate_keys"
    sign_update="$sparkle_dir/bin/sign_update"
    [[ -x "$generate_keys" && -x "$sign_update" ]] || fail "Sparkle signing tools not found in the resolved artifact."
    keychain_public_key="$("$generate_keys" --account "$sparkle_account" -p)"
    [[ "$keychain_public_key" == "$DEATHLY_SPARKLE_PUBLIC_KEY" ]] ||
        fail "Sparkle's Keychain public key does not match the configured public key."
    plutil -insert SUPublicEDKey -string "$DEATHLY_SPARKLE_PUBLIC_KEY" "$info"
    plutil -insert SUFeedURL -string "$repo_url/releases/latest/download/$feed_name" "$info"

    profile="$contents/embedded.provisionprofile"
    cp "$DEATHLY_PROVISIONING_PROFILE" "$profile"
    profile_payload="$work_dir/profile.plist"
    security cms -D -i "$profile" -o "$profile_payload"
    application_id="$(/usr/libexec/PlistBuddy -c "Print :Entitlements:com.apple.application-identifier" "$profile_payload")"
    team_id="$(plutil -extract TeamIdentifier.0 raw -o - "$profile_payload")"
    [[ "$application_id" == *."$bundle_id" && "$application_id" != *'*'* && -n "$team_id" ]] ||
        fail "Provisioning profile must authorize the explicit app ID $bundle_id."

    entitlements="$work_dir/release.entitlements"
    cp "$package_dir/Packaging/DeveloperID.entitlements" "$entitlements"
    /usr/libexec/PlistBuddy -c "Set :com.apple.application-identifier $application_id" "$entitlements"
    /usr/libexec/PlistBuddy -c "Set :com.apple.developer.team-identifier $team_id" "$entitlements"
    /usr/libexec/PlistBuddy -c "Set :keychain-access-groups:0 $application_id" "$entitlements"
    app_sign_options=(--entitlements "$entitlements")
fi

# This app does not enable Sparkle's optional XPC services.
sparkle_version="$framework/Versions/Current"
rm -rf "$sparkle_version/XPCServices" "$framework/XPCServices"
xcrun lipo "$sparkle_version/Autoupdate" -verify_arch arm64 x86_64
xcrun lipo "$sparkle_version/Updater.app/Contents/MacOS/Updater" -verify_arch arm64 x86_64
codesign "${sign_options[@]}" "$sparkle_version/Autoupdate"
codesign "${sign_options[@]}" "$sparkle_version/Updater.app"
codesign "${sign_options[@]}" "$framework"
codesign "${sign_options[@]}" ${app_sign_options[@]+"${app_sign_options[@]}"} "$app"
codesign --verify --deep --strict "$app"
if [[ "$mode" == release || -n "${DEATHLY_ZIG:-}" ]]; then
    [[ -s "$resources/WizardLogin.exe" ]] || fail "Quick sign-in helper is missing."
    [[ "$(plutil -extract DLWizardLoginSHA256 raw -o - "$info")" == "$(shasum -a 256 "$resources/WizardLogin.exe" | awk '{print $1}')" ]] ||
        fail "Quick sign-in helper digest does not match."
fi

if [[ "$mode" == release ]]; then
    signed_team="$(codesign -dvv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
    [[ "$signed_team" == "$team_id" ]] || fail "The provisioning profile and signing certificate belong to different teams."

    notary_zip="$work_dir/notary.zip"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$notary_zip"
    xcrun notarytool submit "$notary_zip" --keychain-profile "$DEATHLY_NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose "$app"

fi

disk_contents="$work_dir/disk"
mkdir "$disk_contents"
ditto "$app" "$disk_contents/DeathlyLauncher.app"
ln -s /Applications "$disk_contents/Applications"
dmg="$artifact_dir/DeathlyLauncher-macOS.dmg"
hdiutil create -srcfolder "$disk_contents" -volname DeathlyLauncher -format UDZO "$dmg"
hdiutil verify "$dmg"

if [[ "$mode" == release ]]; then
    codesign --sign "$DEATHLY_SIGNING_IDENTITY" --timestamp "$dmg"
    xcrun notarytool submit "$dmg" --keychain-profile "$DEATHLY_NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
    hdiutil verify "$dmg"
    codesign --verify --strict "$dmg"

    archive="$artifact_dir/$archive_name"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
    signature="$("$sign_update" --account "$sparkle_account" -p "$archive")"
    [[ "$signature" =~ ^[A-Za-z0-9+/]{86}==$ ]] || fail "Sparkle did not return an EdDSA signature."
    "$sign_update" --account "$sparkle_account" --verify "$archive" "$signature"
    printf '%s\n' "$signature" > "$archive.sig"
    archive_length="$(stat -f %z "$archive")"
    publication_date="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
    feed="$artifact_dir/$feed_name"
    cat > "$feed" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>DeathlyLauncher</title>
    <sparkle:bundleIdentifier>$bundle_id</sparkle:bundleIdentifier>
    <item>
      <title>DeathlyLauncher $version</title>
      <link>$repo_url/releases/tag/v$version</link>
      <pubDate>$publication_date</pubDate>
      <sparkle:version>$build_number</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <enclosure url="$repo_url/releases/download/v$version/$archive_name"
                 sparkle:edSignature="$signature" length="$archive_length" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
    "$sign_update" --account "$sparkle_account" "$feed"
    "$sign_update" --account "$sparkle_account" --verify "$feed"
fi

# Claim the destination after verification so concurrent runs cannot mix outputs.
mkdir "$output" || fail "Cannot create the output directory at $output."
mv "$artifact_dir"/* "$output/"
printf 'Built %s\n' "$output"
