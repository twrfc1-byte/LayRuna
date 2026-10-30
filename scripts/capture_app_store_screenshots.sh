#!/usr/bin/env bash
# Capture 8 App Store screenshots using DEBUG harness: -LayRunaScreenshot <scenario>
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DEVICE_NAME="${IPHONE_SIM_DEVICE:-iPhone Air}"
BUNDLE_ID="com.necole.LayRuna"
DERIVED="${LAYRUNA_SCREENSHOT_DERIVED:-${HOME}/Library/Caches/LayRunaScreenshotDerivedData}"
SKIP_BUILD="${SKIP_BUILD:-0}"
APP_DEFAULT="$DERIVED/Build/Products/Debug-iphonesimulator/LayRuna.app"
POST_LAUNCH_SLEEP="${SCREENSHOT_POST_LAUNCH_SLEEP:-8}"
POST_CAFE_SLEEP="${SCREENSHOT_POST_CAFE_SLEEP:-12}"
POST_PAYWALL_SLEEP="${SCREENSHOT_POST_PAYWALL_SLEEP:-10}"
MIN_BYTES_OK="${SCREENSHOT_MIN_BYTES_OK:-140000}"
MAX_RETRIES="${SCREENSHOT_MAX_RETRIES:-4}"

mkdir -p "${ROOT}/AppStoreScreenshots"

sanitize_xattrs() {
  local target="$1"
  if [[ -e "$target" ]]; then
    xattr -cr "$target" 2>/dev/null || true
  fi
}

echo "==> Sanitizing extended attributes"
sanitize_xattrs "$ROOT/LayRuna"
sanitize_xattrs "$ROOT/LayRuna.xcodeproj"
sanitize_xattrs "$ROOT/LayRuna.xcworkspace"

echo "==> Resolving simulator: ${DEVICE_NAME}"
UDID="$(xcrun simctl list devices available | sed -n "s/^[[:space:]]*${DEVICE_NAME//\//\\/} (\([A-F0-9-]*\)).*/\1/p" | head -n 1)"
if [[ -z "${UDID:-}" ]]; then
  echo "Device '${DEVICE_NAME}' not found."
  xcrun simctl list devices available | sed -n '/iPhone/p' || true
  exit 1
fi

echo "==> Booting ${UDID}"
xcrun simctl boot "${UDID}" 2>/dev/null || true
open -a Simulator >/dev/null 2>&1 || true
xcrun simctl bootstatus "${UDID}" -b 2>/dev/null || true
sleep 2

find_layruna_app_in_deriveddata() {
  local best="" best_m=0 m p
  while IFS= read -r p; do
    [[ -d "$p" ]] || continue
    m="$(stat -f %m "$p" 2>/dev/null || echo 0)"
    if [[ "$m" -gt "$best_m" ]]; then
      best_m="$m"
      best="$p"
    fi
  done < <(find "${HOME}/Library/Developer/Xcode/DerivedData" -path '*/Build/Products/Debug-iphonesimulator/LayRuna.app' -type d 2>/dev/null)
  [[ -n "$best" ]] && printf '%s' "$best"
}

if [[ "${SKIP_BUILD}" == "1" ]]; then
  APP=""
  if [[ -n "${LAYRUNA_SIM_APP:-}" && -d "${LAYRUNA_SIM_APP}" ]]; then
    APP="${LAYRUNA_SIM_APP}"
  elif [[ -d "$APP_DEFAULT" ]]; then
    APP="$APP_DEFAULT"
  else
    DISCOVERED="$(find_layruna_app_in_deriveddata)"
    if [[ -n "$DISCOVERED" ]]; then
      APP="$DISCOVERED"
    fi
  fi
  if [[ -z "$APP" || ! -d "$APP" ]]; then
    echo "SKIP_BUILD=1 but LayRuna.app was not found."
    echo "Run with LAYRUNA_SIM_APP=\"/full/path/to/Debug-iphonesimulator/LayRuna.app\""
    exit 1
  fi
  echo "==> Using existing app (SKIP_BUILD): $APP"
else
  rm -rf "$DERIVED" 2>/dev/null || true
  echo "==> Building Debug simulator app"
  xcodebuild \
    -scheme LayRuna \
    -configuration Debug \
    -sdk iphonesimulator \
    -destination "generic/platform=iOS Simulator" \
    -derivedDataPath "$DERIVED" \
    build \
    CODE_SIGNING_ALLOWED=YES \
    CODE_SIGN_IDENTITY=- \
    ONLY_ACTIVE_ARCH=YES \
    EXCLUDED_ARCHS=x86_64
  APP="$APP_DEFAULT"
  if [[ ! -d "$APP" ]]; then
    echo "Build succeeded but app not found at: $APP"
    exit 1
  fi
fi

echo "==> Installing app"
xcrun simctl install "$UDID" "$APP"
xcrun simctl ui "$UDID" appearance light 2>/dev/null || true
# Prevent permission popups from covering screenshots (especially Cafe).
xcrun simctl privacy "$UDID" grant microphone "$BUNDLE_ID" 2>/dev/null || true
xcrun simctl privacy "$UDID" grant speech-recognition "$BUNDLE_ID" 2>/dev/null || true

declare -a SHOTS=(
  "01-home-dashboard:home"
  "02-flashcard-study:flashcard"
  "03-ai-cafe:cafe"
  "04-games-hub:games"
  "05-tutor-personalities:tutors"
  "06-placement-cefr-result:placement"
  "07-goal-station:goals"
  "08-paywall:paywall"
)

capture_one() {
  local fname="$1"
  local scene="$2"
  local out_png="${ROOT}/AppStoreScreenshots/${fname}.png"
  local attempt=1
  local bytes=0
  local sleep_s="$POST_LAUNCH_SLEEP"

  if [[ "$scene" == "cafe" ]]; then
    sleep_s="$POST_CAFE_SLEEP"
  elif [[ "$scene" == "paywall" ]]; then
    sleep_s="$POST_PAYWALL_SLEEP"
  fi

  while [[ "$attempt" -le "$MAX_RETRIES" ]]; do
    echo "==> Capturing ${fname} (scenario=${scene}, attempt=${attempt}/${MAX_RETRIES})"
    xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
    xcrun simctl spawn "$UDID" defaults write "$BUNDLE_ID" LayRuna_screenshot_scenario_pending -string "$scene" 2>/dev/null || true
    xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE_ID" -LayRunaScreenshot "$scene" >/dev/null || true
    sleep "$sleep_s"
    xcrun simctl io "$UDID" screenshot "$out_png"
    bytes="$(stat -f %z "$out_png" 2>/dev/null || echo 0)"
    if [[ "$bytes" -ge "$MIN_BYTES_OK" ]]; then
      echo "    OK (${bytes} bytes)"
      return 0
    fi
    echo "    too small (${bytes} bytes), retrying with extra wait..."
    sleep_s="$(awk "BEGIN { print ${sleep_s} + 2 }")"
    attempt=$((attempt + 1))
  done

  echo "    WARNING: kept ${out_png} at ${bytes} bytes after retries"
  return 0
}

for entry in "${SHOTS[@]}"; do
  fname="${entry%%:*}"
  scene="${entry##*:}"
  capture_one "$fname" "$scene"
done

echo "==> Done. PNGs in ${ROOT}/AppStoreScreenshots/"
