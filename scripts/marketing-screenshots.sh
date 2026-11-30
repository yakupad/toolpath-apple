#!/bin/zsh
# Captures raw App Store screenshots (iPhone, iPad, Mac) for every store
# locale with the debug launch flags, then composes them with the app's
# MarketingShots renderer. Output: build/marketing/out/<device>/<locale>/.
#
#   scripts/marketing-screenshots.sh            # everything
#   LOCALES="en-US tr" scripts/marketing-screenshots.sh
set -euo pipefail
cd "$(dirname "$0")/.."

IPHONE=${IPHONE:-"iPhone 18 Pro Max"}
IPAD=${IPAD:-"iPad Pro 13-inch (M5)"}
LOCALES=(${=${LOCALES:-en-US tr de-DE es-ES it ru ja zh-Hans ar-SA}})
BUNDLE=com.yakupad.toolpath
RAW=build/marketing/raw
OUT=build/marketing/out
DD=build/dd

typeset -A LANGS=(en-US en tr tr de-DE de es-ES es it it ru ru ja ja zh-Hans zh-Hans ar-SA ar)
typeset -A REGION=(en-US en_US tr tr_TR de-DE de_DE es-ES es_ES it it_IT ru ru_RU ja ja_JP zh-Hans zh_CN ar-SA ar_SA)
typeset -A SHOT=(
  01_preview  "-openSample -cameraZoom 1.15"
  02_warnings "-openDanger -cameraZoom 1.15"
  03_preflight "-openSample -panel preflight -panelExpanded"
  04_lathe    "-openLatheSample -cameraZoom 1.2"
  05_feeds    "-tab calculate -screen feeds"
  06_dark     "-openSample -cameraZoom 1.15 -appearance dark"
)
COMMON=(-skipOnboarding -onboarded YES)

echo "› Building"
xcodebuild -project Toolpath.xcodeproj -scheme Toolpath -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath $DD build -quiet
xcodebuild -project Toolpath.xcodeproj -scheme Toolpath -destination 'platform=macOS' \
  -derivedDataPath $DD build -quiet
SIM_APP=$DD/Build/Products/Debug-iphonesimulator/Toolpath.app
MAC_APP=$DD/Build/Products/Debug/Toolpath.app
MAC_DOCS=~/Library/Containers/$BUNDLE/Data/Documents

capture_sim() { # device-name folder
  local device=$1 folder=$2
  xcrun simctl boot "$device" 2>/dev/null || true
  xcrun simctl bootstatus "$device" -b >/dev/null
  xcrun simctl status_bar "$device" override --time 9:41 --batteryState charged --batteryLevel 100 \
    --cellularBars 4 --wifiBars 3
  xcrun simctl install "$device" $SIM_APP
  for locale in $LOCALES; do
    mkdir -p $RAW/$folder/$locale
    for shot in ${(ok)SHOT}; do
      xcrun simctl terminate "$device" $BUNDLE 2>/dev/null || true
      local args=${SHOT[$shot]}
      # The iPad canvas is roomy: no extra zoom there.
      [[ $folder == ipad ]] && args=${args//1.15/1.0}
      xcrun simctl launch "$device" $BUNDLE ${COMMON[@]} ${=args} \
        -AppleLanguages "(${LANGS[$locale]})" -AppleLocale ${REGION[$locale]} >/dev/null
      sleep 4
      xcrun simctl io "$device" screenshot $RAW/$folder/$locale/$shot.png >/dev/null 2>&1
    done
  done
  xcrun simctl terminate "$device" $BUNDLE 2>/dev/null || true
}

# Window number of the app's 1440×900 screenshot window (the app's own
# container is not readable from here, so ask the window server).
mac_window_id() {
  swift - <<'SWIFT'
import AppKit
let pids = NSRunningApplication.runningApplications(withBundleIdentifier: "com.yakupad.toolpath").map(\.processIdentifier)
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list where pids.contains(w[kCGWindowOwnerPID as String] as? Int32 ?? -1) {
    if let b = w[kCGWindowBounds as String] as? [String: Any], (b["Width"] as? Double) == 1440 {
        print(w[kCGWindowNumber as String]!); break
    }
}
SWIFT
}

capture_mac() {
  for locale in $LOCALES; do
    mkdir -p $RAW/mac/$locale
    for shot in ${(ok)SHOT}; do
      [[ -f $RAW/mac/$locale/$shot.png ]] && continue  # resume after a failed run
      pkill -x Toolpath 2>/dev/null || true
      sleep 1
      # The Mac window is wider than a phone: zoom in less.
      open -n $MAC_APP --args ${COMMON[@]} ${=${SHOT[$shot]//1.15/1.0}} -screenshotWindow \
        -AppleLanguages "(${LANGS[$locale]})" -AppleLocale ${REGION[$locale]}
      local id=""
      for _ in {1..20}; do sleep 1; id=$(mac_window_id); [[ -n $id ]] && break; done
      sleep 3
      for _ in {1..3}; do
        screencapture -o -x -l "$id" $RAW/mac/$locale/$shot.png 2>/dev/null && break
        sleep 2; id=$(mac_window_id)
      done
    done
  done
  pkill -x Toolpath 2>/dev/null || true
}

[[ ${SKIP_IOS:-0} == 1 ]] || { echo "› iPhone"; capture_sim "$IPHONE" iphone; echo "› iPad"; capture_sim "$IPAD" ipad; }
[[ ${SKIP_MAC:-0} == 1 ]] || { echo "› Mac"; capture_mac; }

echo "› Composing"
# Composed in the iPhone simulator, whose container is readable from here.
xcrun simctl boot "$IPHONE" 2>/dev/null || true
xcrun simctl bootstatus "$IPHONE" -b >/dev/null
xcrun simctl install "$IPHONE" $SIM_APP  # the current renderer, even with SKIP_IOS
DATA=$(xcrun simctl get_app_container "$IPHONE" $BUNDLE data)/Documents
rm -rf $DATA/marketing $DATA/marketing-raw
cp -R $RAW $DATA/marketing-raw
xcrun simctl terminate "$IPHONE" $BUNDLE 2>/dev/null || true
xcrun simctl launch "$IPHONE" $BUNDLE -skipOnboarding -renderMarketing "$DATA/marketing-raw" >/dev/null
for _ in {1..180}; do [[ -f $DATA/marketing/DONE ]] && break; sleep 1; done
xcrun simctl terminate "$IPHONE" $BUNDLE 2>/dev/null || true
rm -rf $OUT && mkdir -p $OUT && cp -R $DATA/marketing/. $OUT/ && rm -f $OUT/DONE
echo "Done: $OUT"
