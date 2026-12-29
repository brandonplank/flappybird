#!/bin/bash
#
# Makes the files for a release, named after MARKETING_VERSION in
# Version.xcconfig:
#
#   dist/FlappyBird-<version>.dmg         Mac app, to drag into Applications
#   dist/FlappyBird-<version>.ipa         iPhone and iPad app, for sideloading
#   dist/FlappyBird-<version>-no-watch.ipa
#                                         The same, without the Apple Watch app
#   dist/FlappyBird-<version>-tvOS.ipa    Apple TV app, for sideloading
#   dist/FlappyBird-<version>-watchOS.ipa Apple Watch app on its own
#   dist/FlappyBird-<version>-<platform>-dSYMs.zip
#                                         Makes crash reports readable
#
# Run with --help for the options.

set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: scripts/package.sh [mac] [ios] [tvos] [watchos] [options]

Makes all of them unless you name the ones you want.

  --notarize PROFILE    Have Apple notarize the .dmg. PROFILE is a name saved
                        with "xcrun notarytool store-credentials". Needs a
                        Developer ID certificate.
  -h, --help            Show this help

There are two iPhone .ipa files: one includes the Apple Watch app, and the
"no-watch" one doesn't. The watchOS one is for installing it straight onto a
watch.

The .ipa files are unsigned: the app used to sideload them signs them. The Mac
app is signed with your Developer ID if you have one. Otherwise macOS warns people
about it the first time they open it.
USAGE
}

fail() {
    echo "error: $*" >&2
    exit 1
}

make_mac=false
make_ios=false
make_tvos=false
make_watchos=false
notary_profile=""

while [ $# -gt 0 ]; do
    case "$1" in
        mac) make_mac=true ;;
        ios) make_ios=true ;;
        tvos) make_tvos=true ;;
        watchos) make_watchos=true ;;
        --notarize)
            [ $# -ge 2 ] || fail "--notarize needs a profile name"
            notary_profile="$2"
            shift
            ;;
        -h | --help) usage; exit 0 ;;
        *) usage >&2; fail "unknown option: $1" ;;
    esac
    shift
done

if ! $make_mac && ! $make_ios && ! $make_tvos && ! $make_watchos; then
    make_mac=true
    make_ios=true
    make_tvos=true
    make_watchos=true
fi

[ -z "$notary_profile" ] || $make_mac || fail "--notarize is only for the .dmg"

cd "$(dirname "$0")/.."

project="Flappy Bird.xcodeproj"
mac_entitlements="Flappy Bird/Platforms/macOS/macOS.entitlements"
dist="$PWD/dist"
derived_data="$PWD/build/package"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Ask Xcode rather than reading the file, to get what the apps really use.
version="$(
    xcodebuild -project "$project" -scheme "Flappy Bird" \
        -configuration Release -showBuildSettings 2>/dev/null |
        awk -F' = ' '$1 ~ /^ *MARKETING_VERSION$/ { print $2; exit }'
)"
[ -n "$version" ] || fail "couldn't read MARKETING_VERSION"

name="FlappyBird-$version"
developer_id=""

if $make_mac; then
    developer_id="$(
        security find-identity -v -p codesigning |
            sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1
    )"
    [ -z "$notary_profile" ] || [ -n "$developer_id" ] ||
        fail "notarizing needs a Developer ID Application certificate"
fi

mkdir -p "$dist" "$derived_data"
echo "Packaging Flappy Bird $version"

# archive <scheme> <platform> <name>: builds an unsigned release.
# SKIP_INSTALL is for the watch app, which archives leave out by default because
# it normally goes inside the iPhone app.
archive() {
    local log="$derived_data/$3.log"
    local settings=(CODE_SIGNING_ALLOWED=NO)
    [ "$3" != watchos ] || settings+=(SKIP_INSTALL=NO)
    echo "  Building for $2..."

    if ! xcodebuild archive \
        -project "$project" \
        -scheme "$1" \
        -configuration Release \
        -destination "generic/platform=$2" \
        -derivedDataPath "$derived_data" \
        -archivePath "$work/$3.xcarchive" \
        "${settings[@]}" > "$log" 2>&1
    then
        grep 'error:' "$log" | sort -u >&2 || true
        fail "the $2 build failed. Full log: $log"
    fi

    (cd "$work/$3.xcarchive/dSYMs" && zip -qry "$work/$name-$3-dSYMs.zip" .)
}

# check_version <Info.plist>
check_version() {
    local built
    built="$(plutil -extract CFBundleShortVersionString raw "$1")"
    [ "$built" = "$version" ] ||
        fail "$1 is version $built, not $version. Does a target set its own?"
}

package_mac() {
    archive macOS macOS mac

    local app="$work/dmg/Flappy Bird.app"
    local dmg="$work/$name.dmg"

    mkdir "$work/dmg"
    ditto "$work/mac.xcarchive/Products/Applications/Flappy Bird.app" "$app"
    ln -s /Applications "$work/dmg/Applications"
    check_version "$app/Contents/Info.plist"

    # Apple silicon only runs signed apps, so without a Developer ID, sign it
    # with no identity ("-").
    local sign=(codesign --force --options runtime --sign "${developer_id:--}")
    if [ -n "$developer_id" ]; then
        echo "  Signing as $developer_id..."
        sign+=(--timestamp)
    fi

    # From the inside out: the app's signature covers its frameworks.
    local framework
    for framework in "$app"/Contents/Frameworks/*; do
        [ -e "$framework" ] || continue
        "${sign[@]}" "$framework" 2>> "$derived_data/mac.log"
    done
    "${sign[@]}" --entitlements "$mac_entitlements" "$app" 2>> "$derived_data/mac.log"
    codesign --verify --deep --strict "$app"

    hdiutil create -quiet -volname "Flappy Bird $version" \
        -srcfolder "$work/dmg" -fs HFS+ -format UDZO "$dmg"

    if [ -n "$developer_id" ]; then
        codesign --timestamp --sign "$developer_id" "$dmg"
    fi

    if [ -n "$notary_profile" ]; then
        echo "  Notarizing (this can take a few minutes)..."
        xcrun notarytool submit "$dmg" \
            --keychain-profile "$notary_profile" --wait
        # Fails if Apple didn't accept it.
        xcrun stapler staple "$dmg"
    fi

    mv -f "$dmg" "$work/$name-mac-dSYMs.zip" "$dist/"
}

# package_ipa <scheme> <platform> <name> <app name> <file name>
package_ipa() {
    archive "$1" "$2" "$3"

    local payload="$work/$3/Payload"
    local app="$payload/$4.app"

    mkdir -p "$payload"
    ditto "$work/$3.xcarchive/Products/Applications/$4.app" "$app"
    check_version "$app/Info.plist"

    zip_ipa "$3" "$5"

    # Only the iPhone app has one.
    if [ -d "$app/Watch" ]; then
        check_version "$app/Watch/Flappy Bird watchOS.app/Info.plist"
        rm -rf "$app/Watch"
        zip_ipa "$3" "${5%.ipa}-no-watch.ipa"
    fi

    mv -f "$work/$name-$3-dSYMs.zip" "$dist/"
}

# zip_ipa <name> <file name>
# An .ipa is a zip with the app in a folder called Payload.
zip_ipa() {
    (cd "$work/$1" && zip -qry "$work/$2" Payload)
    mv -f "$work/$2" "$dist/"
}

if $make_mac; then package_mac; fi
if $make_ios; then package_ipa "Flappy Bird" iOS ios "Flappy Bird" "$name.ipa"; fi
if $make_tvos; then package_ipa tvOS tvOS tvos "Flappy Bird" "$name-tvOS.ipa"; fi
if $make_watchos; then
    package_ipa watchOS watchOS watchos "Flappy Bird watchOS" "$name-watchOS.ipa"
fi

echo
echo "Done:"
if $make_mac; then du -h "dist/$name.dmg" "dist/$name-mac-dSYMs.zip"; fi
if $make_ios; then du -h "dist/$name.ipa" "dist/$name-no-watch.ipa" "dist/$name-ios-dSYMs.zip"; fi
if $make_tvos; then du -h "dist/$name-tvOS.ipa" "dist/$name-tvos-dSYMs.zip"; fi
if $make_watchos; then du -h "dist/$name-watchOS.ipa" "dist/$name-watchos-dSYMs.zip"; fi

if [ ! -f Local.xcconfig ]; then
    echo "note: there is no Local.xcconfig, so these builds send no crash reports."
fi
if $make_mac && [ -z "$notary_profile" ]; then
    echo "note: the .dmg isn't notarized, so macOS warns people when they open the app."
fi
