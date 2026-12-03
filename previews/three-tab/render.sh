#!/usr/bin/env bash
set -euo pipefail
app_dir="$RUNNER_TEMP/CrumbPreview.app"
mkdir -p "$app_dir" preview-screenshots

python3 - "$RUNNER_TEMP/CrumbUIShared.swift" <<'PY'
from pathlib import Path
import sys
src = Path("Crumb/ContentView.swift").read_text()
_, tail = src.split("extension View {\n    func crumbScreen(", 1)
tail, _ = tail.split("#Preview {", 1)
Path(sys.argv[1]).write_text("import SwiftUI\n\nextension View {\n    func crumbScreen(" + tail)
PY

python3 - "$app_dir/Info.plist" <<'PY'
from pathlib import Path
import plistlib, sys
Path(sys.argv[1]).write_bytes(plistlib.dumps({
  "CFBundleExecutable": "CrumbPreview",
  "CFBundleIdentifier": "org.crumb.swiftui-preview",
  "CFBundleName": "Crumb UI Preview",
  "CFBundlePackageType": "APPL",
  "CFBundleInfoDictionaryVersion": "6.0",
  "CFBundleShortVersionString": "1.0",
  "CFBundleVersion": "1",
  "LSRequiresIPhoneOS": True,
  "MinimumOSVersion": "16.4",
  "CFBundleSupportedPlatforms": ["iPhoneSimulator"],
  "UIDeviceFamily": [1, 2],
  "UILaunchScreen": {},
  "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait"]
}))
PY

sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
arch="$(uname -m)"
xcrun --sdk iphonesimulator swiftc -parse-as-library \
  -sdk "$sdk" -target "$arch-apple-ios16.4-simulator" \
  previews/three-tab/NavigationPreview.swift "$RUNNER_TEMP/CrumbUIShared.swift" \
  -o "$app_dir/CrumbPreview"
codesign --force --sign - "$app_dir"

xcrun simctl list devices available -j > "$RUNNER_TEMP/crumb-devices.json"
device="$(python3 - "$RUNNER_TEMP/crumb-devices.json" <<'PY'
import json,sys
ds=json.load(open(sys.argv[1]))["devices"]
phones=[d for rt,group in ds.items() if "iOS" in rt for d in group if d["name"].startswith("iPhone")]
if not phones:
    raise SystemExit("No iOS simulator is installed")
phones.sort(key=lambda d: (d["name"] not in ("iPhone 16 Pro", "iPhone 17 Pro"), d["state"] != "Booted"))
print(phones[0]["udid"])
PY
)"
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100 || true
xcrun simctl install "$device" "$app_dir"
for appearance in light dark; do
  xcrun simctl ui "$device" appearance "$appearance"
  if [ "$appearance" = light ]; then
    scenes="explore results detail versions activity favourites files file profile settings"
  else
    scenes="detail activity files"
  fi
  for scene in $scenes; do
    xcrun simctl terminate "$device" org.crumb.swiftui-preview >/dev/null 2>&1 || true
    xcrun simctl launch "$device" org.crumb.swiftui-preview "scene-$scene"
    sleep 3
    xcrun simctl io "$device" screenshot "preview-screenshots/${appearance}-${scene}.png"
  done
done
