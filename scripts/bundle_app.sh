#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Gemini Web Studio"
EXECUTABLE_NAME="GeminiWebStudio"
BUNDLE_ID="com.gemini-web-mcp.studio"
VERSION="${STUDIO_VERSION:-0.5.5}"
BUILD_NUMBER="${STUDIO_BUILD_NUMBER:-11}"

CONFIG="release"
UNIVERSAL="false"
INSTALL_TO_USER_APPS="false"
SIGN_IDENTITY="${CODESIGN_IDENTITY:-auto}"
TMP_ICON_DIR=""

trap '[[ -n "${TMP_ICON_DIR:-}" && -d "$TMP_ICON_DIR" ]] && rm -rf "$TMP_ICON_DIR"' EXIT

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) CONFIG="debug"; shift ;;
    --release) CONFIG="release"; shift ;;
    --universal) UNIVERSAL="true"; shift ;;
    --install) INSTALL_TO_USER_APPS="true"; shift ;;
    --sign)
      [[ $# -lt 2 ]] && { echo "Error: --sign requires a codesigning identity argument" >&2; exit 1; }
      SIGN_IDENTITY="$2"; shift 2 ;;
    -h|--help)
      echo "Usage: scripts/bundle_app.sh [--debug|--release] [--universal] [--install] [--sign <identity>]"
      exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

echo "==> Building $EXECUTABLE_NAME ($CONFIG$( [[ "$UNIVERSAL" == "true" ]] && echo ", universal arm64+x86_64" ))..."
cd "$ROOT_DIR"
BUILD_ARGS=(-c "$CONFIG")
[[ "$UNIVERSAL" == "true" ]] && BUILD_ARGS+=(--arch arm64 --arch x86_64)
swift build "${BUILD_ARGS[@]}" --product "$EXECUTABLE_NAME"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
BIN_PATH="$BIN_DIR/$EXECUTABLE_NAME"
[[ -x "$BIN_PATH" ]] || { echo "Error: compiled binary not found at $BIN_PATH" >&2; exit 1; }

APP_DIR="$ROOT_DIR/dist/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$EXECUTABLE_NAME"
chmod +x "$MACOS_DIR/$EXECUTABLE_NAME"
for res_bundle in "$BIN_DIR"/*.bundle; do
  [[ -d "$res_bundle" ]] && cp -R "$res_bundle" "$RESOURCES_DIR/"
done

ICON_KEY=""
if command -v iconutil >/dev/null 2>&1 && command -v swift >/dev/null 2>&1; then
  TMP_ICON_DIR="$(mktemp -d)"
  ICONSET_DIR="$TMP_ICON_DIR/AppIcon.iconset"
  mkdir -p "$ICONSET_DIR"
  if swift - "$ICONSET_DIR" << 'SWIFT'
import AppKit
import CoreGraphics
import Foundation

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32), ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256), ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512), ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
let cs = CGColorSpaceCreateDeviceRGB()
func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
func grad(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)! }

for (filename, px) in sizes {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    let s = CGFloat(px), inset = s * 0.095, cx = s * 0.5, cy = s * 0.5
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let squircle = CGPath(roundedRect: rect, cornerWidth: rect.width * 0.2237, cornerHeight: rect.width * 0.2237, transform: nil)

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.020), blur: s * 0.048, color: rgba(0, 0, 0, 0.16))
    cg.setFillColor(rgba(1, 1, 1))
    cg.addPath(squircle)
    cg.fillPath()
    cg.restoreGState()

    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()
    cg.drawLinearGradient(grad([rgba(1, 1, 1), rgba(0.992, 0.994, 0.998), rgba(0.957, 0.965, 0.980)], [0, 0.65, 1]), start: CGPoint(x: cx, y: rect.maxY), end: CGPoint(x: cx, y: rect.minY), options: [])
    cg.drawRadialGradient(grad([rgba(0.620, 0.824, 1, 0.16), rgba(0.761, 0.886, 0.992, 0.06), rgba(1, 1, 1, 0)], [0, 0.48, 1]), startCenter: CGPoint(x: cx, y: cy), startRadius: 0, endCenter: CGPoint(x: cx, y: cy), endRadius: rect.width * 0.44, options: [])

    let r = rect.width * 0.365, c1 = r * 0.345, c2 = r * 0.115, tipWidth = r * 0.088
    let star = CGMutablePath()
    star.move(to: CGPoint(x: cx, y: cy + r))
    star.addCurve(to: CGPoint(x: cx + r, y: cy), control1: CGPoint(x: cx + c2, y: cy + c1), control2: CGPoint(x: cx + c1, y: cy + c2))
    star.addCurve(to: CGPoint(x: cx, y: cy - r), control1: CGPoint(x: cx + c1, y: cy - c2), control2: CGPoint(x: cx + c2, y: cy - c1))
    star.addCurve(to: CGPoint(x: cx - r, y: cy), control1: CGPoint(x: cx - c2, y: cy - c1), control2: CGPoint(x: cx - c1, y: cy - c2))
    star.addCurve(to: CGPoint(x: cx, y: cy + r), control1: CGPoint(x: cx - c1, y: cy + c2), control2: CGPoint(x: cx - c2, y: cy + c1))
    star.closeSubpath()

    let maskCtx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    maskCtx.setFillColor(gray: 0, alpha: 1)
    maskCtx.fill(CGRect(x: 0, y: 0, width: px, height: px))
    maskCtx.setFillColor(gray: 1, alpha: 1)
    maskCtx.setStrokeColor(gray: 1, alpha: 1)
    maskCtx.setLineWidth(tipWidth)
    maskCtx.setLineJoin(.round)
    maskCtx.setLineCap(.round)
    maskCtx.addPath(star)
    maskCtx.drawPath(using: .fillStroke)

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.010), blur: s * 0.028, color: rgba(0.16, 0.34, 0.72, 0.22))
    cg.setFillColor(rgba(0.259, 0.522, 0.957))
    cg.setStrokeColor(rgba(0.259, 0.522, 0.957))
    cg.setLineWidth(tipWidth)
    cg.setLineJoin(.round)
    cg.addPath(star)
    cg.drawPath(using: .fillStroke)
    cg.restoreGState()

    cg.saveGState()
    cg.clip(to: CGRect(x: 0, y: 0, width: s, height: s), mask: maskCtx.makeImage()!)
    cg.drawLinearGradient(grad([rgba(0.259, 0.545, 1), rgba(0.102, 0.451, 0.910)], [0, 1]), start: CGPoint(x: cx + r, y: cy + r * 0.20), end: CGPoint(x: cx - r * 0.4, y: cy - r * 0.5), options: [])
    for lobe in [
        (cx - r * 0.08, cy + r * 0.94, r * 1.06, 0.937, 0.255, 0.208, 1.0),
        (cx - r * 0.94, cy - r * 0.04, r * 1.00, 0.996, 0.745, 0.020, 1.0),
        (cx - r * 0.08, cy - r * 0.94, r * 1.06, 0.196, 0.678, 0.341, 1.0),
        (cx + r * 0.16, cy + r * 0.16, r * 0.56, 1.0, 1.0, 1.0, 0.20),
    ] {
        let p = CGPoint(x: lobe.0, y: lobe.1)
        cg.drawRadialGradient(grad([rgba(lobe.3, lobe.4, lobe.5, lobe.6), rgba(lobe.3, lobe.4, lobe.5, lobe.6 * 0.85), rgba(lobe.3, lobe.4, lobe.5, 0)], [0, 0.45, 1]), startCenter: p, startRadius: 0, endCenter: p, endRadius: lobe.2, options: [])
    }
    cg.restoreGState()
    cg.restoreGState()

    cg.setStrokeColor(rgba(1, 1, 1, 0.70))
    cg.setLineWidth(max(0.75, s * 0.004))
    cg.addPath(squircle)
    cg.strokePath()
    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .png, properties: [:]) {
        try data.write(to: iconsetURL.appendingPathComponent(filename))
    }
}
SWIFT
  then
    if iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns" 2>/dev/null; then
      ICON_KEY=$'    <key>CFBundleIconFile</key>\n    <string>AppIcon</string>'
    fi
  fi
fi

BUILD_COMMIT="$(git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || true)"
REMOTE_URL="$(git -C "$ROOT_DIR" remote get-url origin 2>/dev/null || echo "https://github.com/Luckycat133/gemini-web-app.git")"

cat > "$CONTENTS_DIR/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string><string>zh-Hant</string><string>ja</string><string>ko</string><string>es</string></array>
    <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
    <key>CFBundleExecutable</key><string>${EXECUTABLE_NAME}</string>
${ICON_KEY}
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>${APP_NAME}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSAppleEventsUsageDescription</key><string>Gemini Web Studio needs Automation permission to inspect Gemini.app status and coordinate local browser cookie refreshes.</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>StudioBuildCommit</key><string>${BUILD_COMMIT}</string>
    <key>StudioRemoteURL</key><string>${REMOTE_URL}</string>
</dict>
</plist>
PLIST
plutil -lint "$CONTENTS_DIR/Info.plist" >/dev/null

if [[ "$SIGN_IDENTITY" == "auto" ]]; then
  IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  if echo "$IDENTITIES" | grep -Fq '"Gemini Web Studio Local Signing"'; then
    SIGN_IDENTITY="Gemini Web Studio Local Signing"
  elif DEV_ID="$(echo "$IDENTITIES" | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1)" && [[ -n "$DEV_ID" ]]; then
    SIGN_IDENTITY="$DEV_ID"
  elif APPLE_DEV="$(echo "$IDENTITIES" | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -n 1)" && [[ -n "$APPLE_DEV" ]]; then
    SIGN_IDENTITY="$APPLE_DEV"
  else
    SIGN_IDENTITY="-"
  fi
fi

echo "==> Codesigning ($SIGN_IDENTITY)..."
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "    (Tip: run ./scripts/setup_local_signing_cert.sh once so macOS TCC permissions survive updates)"
  codesign --force --sign - "$APP_DIR"
else
  codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" "$APP_DIR" 2>/dev/null || codesign --force --sign "$SIGN_IDENTITY" "$APP_DIR"
fi
codesign --verify --verbose=2 "$APP_DIR"
echo "==> Assembled: $APP_DIR ($(du -sh "$APP_DIR" | awk '{print $1}'))"

reload_agent() {
  local label="$1"
  local plist="$HOME/Library/LaunchAgents/${label}.plist"
  if [[ -f "$plist" ]] && grep -Fq "Gemini Web Studio.app" "$plist"; then
    local uid_num
    uid_num="$(id -u)"
    launchctl bootout "gui/${uid_num}" "$plist" 2>/dev/null || true
    sleep 0.5
    launchctl bootstrap "gui/${uid_num}" "$plist" 2>/dev/null || true
    echo "==> Reloaded LaunchAgent: $label (refreshed code signature)"
  fi
}

if [[ "$INSTALL_TO_USER_APPS" == "true" ]]; then
  DEST="$HOME/Applications/$APP_NAME.app"
  STAGING="$HOME/Applications/.${APP_NAME}.staging.app"
  mkdir -p "$HOME/Applications"
  rm -rf "$STAGING"
  ditto "$APP_DIR" "$STAGING"
  rm -rf "$DEST"
  mv "$STAGING" "$DEST"
  codesign --verify --verbose=1 "$DEST"
  echo "==> Installed: $DEST"
  reload_agent "com.gemini-auto-approver.watch"
  reload_agent "com.gemini-web-mcp.cookie-refresh"
fi
