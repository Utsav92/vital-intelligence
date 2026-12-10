#!/bin/bash
# Records the iPhone and Watch feature tours and joins them into one captioned video.
# Needs a quiet machine: simulators plus recording use several GB while they run.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd); cd "$ROOT"
PHONE=${PHONE:-B234FFAF-E7B0-4B6A-AE5D-F06CBAF5989E}   # iPhone 18 Pro
WATCH=${WATCH:-2B158BE8-FAC2-4F1E-877D-216508DEFD05}   # Apple Watch Series 12 46mm
OUT=${OUT:-$ROOT/Documentation/Demo}; W=$ROOT/build/demo; mkdir -p "$OUT" "$W"
free_mb() { df -m /System/Volumes/Data | awk 'NR==2{print $4}'; }
[ "$(free_mb)" -ge "${MIN_MB:-6000}" ] || { echo "Need ${MIN_MB:-6000} MB free; there is $(free_mb) MB."; exit 1; }

take() { # name udid scheme platform test products-dir app-to-install
  [ "$(free_mb)" -ge 1500 ] || { echo "Low disk, stopping."; exit 1; }
  xcrun simctl bootstatus "$2" -b >/dev/null
  if [ -n "${7:-}" ]; then
    xcrun simctl uninstall "$2" "$(plutil -extract CFBundleIdentifier raw "$7/Info.plist")"
    xcrun simctl install "$2" "$7"; sleep 5
  fi
  xcrun simctl io "$2" recordVideo --codec=h264 --force "$W/$1.mov" 2>"$W/$1.rec" & local rec=$!
  until grep -q "Recording started" "$W/$1.rec"; do sleep 0.1; done
  perl -MTime::HiRes=time -e 'printf "%.3f\n", time' >"$W/$1.start"
  TEST_RUNNER_DEMO_TOUR=1 xcodebuild -project VitalIntelligence.xcodeproj -scheme "$3" -destination "platform=$4,id=$2" \
    -derivedDataPath build -parallel-testing-enabled NO -collect-test-diagnostics never \
    -only-testing:"$5" test-without-building >"$W/$1.log" 2>&1
  local rc=$?
  kill -INT $rec; wait $rec
  [ $rc = 0 ] && [ -s "$W/$1.mov" ] || { echo "$1 failed: see $W/$1.log"; exit 1; }
  ffmpeg -nostdin -loglevel error -y -i "$W/$1.mov" -vf "fps=30,scale=-2:1000" -c:v libx264 -preset veryfast -crf 22 -pix_fmt yuv420p "$W/$1.mp4" && rm "$W/$1.mov"
  echo "$1 done; missed taps: $(grep -c 'TOUR MISSED' "$W/$1.log")"
}

build() { xcodebuild -project VitalIntelligence.xcodeproj -scheme "$1" -destination "platform=$2,id=$3" -derivedDataPath build build-for-testing >"$W/build.log" 2>&1 || { echo "Build failed: $W/build.log"; exit 1; }; }

build VitalIntelligence 'iOS Simulator' "$PHONE"
for n in 1 2 3 4; do
  app=""; [ $n = 1 ] && app="$ROOT/build/Build/Products/Debug-iphonesimulator/VitalIntelligence.app"
  take iphone$n "$PHONE" VitalIntelligence 'iOS Simulator' VitalIntelligenceUITests/DemoTour/testPart$n "" "$app"
done
xcrun simctl shutdown "$PHONE"
build VitalIntelligenceWatch 'watchOS Simulator' "$WATCH"
take watchintro "$WATCH" VitalIntelligenceWatch 'watchOS Simulator' VitalIntelligenceWatchUITests/WatchDemoIntro/testIntro "" \
  "$ROOT/build/Build/Products/Debug-watchsimulator/VitalIntelligenceWatch.app"
take watch "$WATCH" VitalIntelligenceWatch 'watchOS Simulator' VitalIntelligenceWatchUITests/WatchDemoTour/testTour "" \
  "$ROOT/build/Build/Products/Debug-watchsimulator/VitalIntelligenceWatch.app"
xcrun simctl shutdown "$WATCH"
python3 "$ROOT/Scripts/demo_video/join.py" "$W" "$OUT/vital-demo.mp4" && open "$OUT/vital-demo.mp4"
