#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ticket="$HOME/Library/Caches/SplashyCam-release"
fingerprint() {
    { find SplashyCam Tests -type f ! -name .DS_Store | LC_ALL=C sort | while IFS= read -r file; do
        shasum -a 256 "$file" || exit 1
    done
    shasum -a 256 SplashyCam.xcodeproj/project.pbxproj Launch.plist
    } | shasum -a 256
}
if [[ ${1:-} == verify ]]; then
    if [[ ! -s "$ticket" || "$(cat "$ticket")" != "$(fingerprint)" ]]; then
        echo "error: Run ios/Tests/release.sh on the current native-ios commit before archiving."
        exit 1
    fi
    exit 0
fi
rm -f "$ticket"
check_head() {
    git fetch origin native-ios
    [[ $(git branch --show-current) == native-ios && $(git rev-parse HEAD) == "$(git rev-parse FETCH_HEAD)" &&
       -z $(git status --porcelain -- .) ]] || { echo 'Require a clean, up-to-date native-ios checkout'; exit 1; }
}
check_head
start=$(fingerprint)
root=$(mktemp -d)
sim=$(xcrun simctl create SplashRelease com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation)
cleanup() {
    xcrun simctl shutdown "$sim" >/dev/null 2>&1 || true
    xcrun simctl delete "$sim"
    rm -rf "$root"
}
trap cleanup EXIT
xcrun simctl boot "$sim"
dd="${SPLASH_DERIVED_DATA:-$root/dd}"
xcodebuild -quiet -scheme SplashyCam -configuration Debug -destination "id=$sim" -derivedDataPath "$dd" build
app=txt.teddy.splashycam
xcrun simctl bootstatus "$sim" -b >/dev/null
xcrun simctl install "$sim" "$dd/Build/Products/Debug-iphonesimulator/SplashyCam.app"
xcrun simctl privacy "$sim" grant photos-add "$app"
data=$(xcrun simctl get_app_container "$sim" "$app" data)
report="$data/tmp/check.txt"
run() {
    echo "Checking $*"
    xcrun simctl terminate "$sim" "$app" >/dev/null 2>&1 || true
    rm -f "$report" "$data"/tmp/frame-*.png
    xcrun simctl launch "$sim" "$app" "$@" >/dev/null
    for ((i=0; i<360; i++)); do
        if [[ -f "$report" ]]; then
            case "$(cat "$report")" in
                PASS*|READY) cat "$report"; echo; return 0 ;;
                FAIL*) cat "$report"; echo; exit 1 ;;
            esac
        fi
        sleep 0.5
    done
    echo "Timed out waiting for $*"; exit 1
}
run -checkMovie -checkBox
run -checkMovie -checkHostSave
for mode in basic advanced; do
    flag=''
    if [[ $mode == advanced ]]; then flag=-expectAdvanced; fi
    run -checkMovie -seedSettings $flag
    sleep 1
    run -checkMovie -verifySettings $flag
    for view in scope handheld; do
        live='' clip=-scopeReview
        if [[ $view == handheld ]]; then live=-handheld; clip=''; fi
        for rotation in portrait landscape; do
            side=''
            if [[ $rotation == landscape ]]; then side=-sideways; fi
            run -demo -recording -compare -bubble $flag $live $side
            xcrun simctl io "$sim" screenshot "$root/$mode-$view-$rotation.png"
        done
        run -checkMovie -compare $flag $clip
        for n in 0 30; do cp "$data/tmp/frame-$n.png" "$root/$mode-$view-$n.png"; done
    done
done
for f in "$root"/basic-*.png; do
    cmp "$f" "${f/basic-/advanced-}"
done
echo 'PASS camera and export parity'
run -checkMovie -interruptMovie -withSound
run -checkMovie -verifyRecovery
run -checkMovie -verifyRecovery -retry
check_head
[[ "$start" == "$(fingerprint)" ]]
echo "$start" > "$ticket"
echo "PASS release checks $(git rev-parse --short HEAD)"
