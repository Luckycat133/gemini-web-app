#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Gemini Web Studio"
EXECUTABLE_NAME="GeminiWebStudio"
BUNDLE_ID="com.gemini-web-mcp.studio"
VERSION="0.1.0"
BUILD_NUMBER="1"

CONFIG="release"
INSTALL_TO_USER_APPS="false"
SIGN_IDENTITY="${CODESIGN_IDENTITY:-auto}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug)
      CONFIG="debug"
      shift
      ;;
    --release)
      CONFIG="release"
      shift
      ;;
    --install)
      INSTALL_TO_USER_APPS="true"
      shift
      ;;
    --sign)
      if [[ $# -lt 2 ]]; then
        echo "Error: --sign requires a codesigning identity argument" >&2
        exit 1
      fi
      SIGN_IDENTITY="$2"
      shift 2
      ;;
    -h|--help)
      cat << 'USAGE'
Usage: scripts/bundle_app.sh [OPTIONS]

Build GeminiWebStudio and assemble a signed macOS .app bundle in dist/.

Options:
  --debug            Build in debug configuration
  --release          Build in release configuration (default)
  --install          Copy assembled bundle into ~/Applications/Gemini Web Studio.app
  --sign <identity>  Codesign identity (default: $CODESIGN_IDENTITY or '-' ad-hoc)
  -h, --help         Show this help
USAGE
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

echo "==> Building $EXECUTABLE_NAME ($CONFIG)..."
cd "$ROOT_DIR"
swift build -c "$CONFIG" --product "$EXECUTABLE_NAME"

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN_PATH="$BIN_DIR/$EXECUTABLE_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$EXECUTABLE_NAME"
chmod +x "$MACOS_DIR/$EXECUTABLE_NAME"

# Generate bespoke vector-rendered macOS app icon (.icns) when iconutil is available.
ICON_KEY=""
if command -v iconutil >/dev/null 2>&1 && command -v swift >/dev/null 2>&1; then
  TMP_ICON_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_ICON_DIR"' EXIT
  ICONSET_DIR="$TMP_ICON_DIR/AppIcon.iconset"
  mkdir -p "$ICONSET_DIR"
  if swift - "$ICONSET_DIR" << 'SWIFT'
import AppKit
import CoreGraphics
import Foundation

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in sizes {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    let s = CGFloat(px)
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // macOS Sonoma/Sequoia continuous squircle footprint (~10% optical margin)
    let inset = s * 0.095
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.2237
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Soft macOS dock shadow beneath squircle
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.045,
        color: CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.34)
    )
    cg.setFillColor(CGColor(red: 0.082, green: 0.086, blue: 0.098, alpha: 1.0))
    cg.addPath(squircle)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle for obsidian ceramic surface + subtle aurora depth
    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    // Deep Google Gemini Obsidian base gradient (#191B20 top -> #0F1013 bottom)
    let baseGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.118, green: 0.125, blue: 0.149, alpha: 1.0),
            CGColor(red: 0.075, green: 0.078, blue: 0.094, alpha: 1.0),
            CGColor(red: 0.055, green: 0.059, blue: 0.071, alpha: 1.0),
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    cg.drawLinearGradient(
        baseGrad,
        start: CGPoint(x: s * 0.5, y: rect.maxY),
        end: CGPoint(x: s * 0.5, y: rect.minY),
        options: []
    )

    // Subtle ambient colored halo behind the sparkle on the obsidian ceramic
    let cx = s * 0.5
    let cy = s * 0.5
    let haloGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.259, green: 0.522, blue: 0.957, alpha: 0.22),
            CGColor(red: 0.580, green: 0.360, blue: 0.880, alpha: 0.08),
            CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0),
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    cg.drawRadialGradient(
        haloGrad,
        startCenter: CGPoint(x: cx, y: cy),
        startRadius: 0,
        endCenter: CGPoint(x: cx, y: cy),
        endRadius: rect.width * 0.46,
        options: []
    )

    // Sleek, slender 4-point Google Gemini sparkle with mathematically smooth rounded tips
    let r = rect.width * 0.345
    let innerStar = CGMutablePath()
    let c1 = r * 0.24
    let c2 = r * 0.025
    innerStar.move(to: CGPoint(x: cx, y: cy + r))
    innerStar.addCurve(to: CGPoint(x: cx + r, y: cy), control1: CGPoint(x: cx + c2, y: cy + c1), control2: CGPoint(x: cx + c1, y: cy + c2))
    innerStar.addCurve(to: CGPoint(x: cx, y: cy - r), control1: CGPoint(x: cx + c1, y: cy - c2), control2: CGPoint(x: cx + c2, y: cy - c1))
    innerStar.addCurve(to: CGPoint(x: cx - r, y: cy), control1: CGPoint(x: cx - c2, y: cy - c1), control2: CGPoint(x: cx - c1, y: cy - c2))
    innerStar.addCurve(to: CGPoint(x: cx, y: cy + r), control1: CGPoint(x: cx - c1, y: cy + c2), control2: CGPoint(x: cx - c2, y: cy + c1))
    innerStar.closeSubpath()

    // Render smooth rounded-tip alpha mask (fill + round-joined stroke guarantees zero tangent kinks!)
    let tipWidth = r * 0.095
    let maskCtx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue
    )!
    maskCtx.setFillColor(gray: 0.0, alpha: 1.0)
    maskCtx.fill(CGRect(x: 0, y: 0, width: px, height: px))
    maskCtx.setFillColor(gray: 1.0, alpha: 1.0)
    maskCtx.setStrokeColor(gray: 1.0, alpha: 1.0)
    maskCtx.setLineWidth(tipWidth)
    maskCtx.setLineJoin(.round)
    maskCtx.setLineCap(.round)
    maskCtx.addPath(innerStar)
    maskCtx.drawPath(using: .fillStroke)
    let starMask = maskCtx.makeImage()!

    // Soft ambient drop glow behind the 4-color sparkle
    cg.saveGState()
    cg.setShadow(
        offset: .zero,
        blur: s * 0.036,
        color: CGColor(red: 0.259, green: 0.522, blue: 0.957, alpha: 0.45)
    )
    cg.setFillColor(CGColor(red: 0.259, green: 0.522, blue: 0.957, alpha: 1.0))
    cg.setStrokeColor(CGColor(red: 0.259, green: 0.522, blue: 0.957, alpha: 1.0))
    cg.setLineWidth(tipWidth)
    cg.setLineJoin(.round)
    cg.addPath(innerStar)
    cg.drawPath(using: .fillStroke)
    cg.restoreGState()

    // Clip to the smooth rounded-tip sparkle mask and paint vivid Google 4-color mesh
    cg.saveGState()
    cg.clip(to: CGRect(x: 0, y: 0, width: s, height: s), mask: starMask)

    // Base vivid Google Blue (#4285F4 -> #2B6EF2)
    let blueGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.259, green: 0.545, blue: 1.0, alpha: 1.0),
            CGColor(red: 0.165, green: 0.445, blue: 0.960, alpha: 1.0),
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    cg.drawLinearGradient(
        blueGrad,
        start: CGPoint(x: cx + r, y: cy + r * 0.25),
        end: CGPoint(x: cx - r * 0.4, y: cy - r * 0.5),
        options: []
    )

    func paintLobe(x: CGFloat, y: CGFloat, radius: CGFloat, r cR: CGFloat, g cG: CGFloat, b cB: CGFloat, peakAlpha: CGFloat = 1.0) {
        let g = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: cR, green: cG, blue: cB, alpha: peakAlpha),
                CGColor(red: cR, green: cG, blue: cB, alpha: peakAlpha * 0.82),
                CGColor(red: cR, green: cG, blue: cB, alpha: 0.0),
            ] as CFArray,
            locations: [0.0, 0.44, 1.0]
        )!
        cg.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: radius, options: [])
    }

    // Top lobe: Google Red (#EA4335)
    paintLobe(x: cx - r * 0.08, y: cy + r * 0.92, radius: r * 1.02, r: 0.945, g: 0.245, b: 0.205)
    // Left lobe: Google Yellow (#FBBC04)
    paintLobe(x: cx - r * 0.92, y: cy - r * 0.04, radius: r * 0.98, r: 1.0, g: 0.745, b: 0.02)
    // Bottom lobe: Google Green (#34A853)
    paintLobe(x: cx - r * 0.08, y: cy - r * 0.92, radius: r * 1.02, r: 0.165, g: 0.695, b: 0.345)
    // Subtle center glass sheen
    paintLobe(x: cx + r * 0.20, y: cy + r * 0.18, radius: r * 0.52, r: 1.0, g: 1.0, b: 1.0, peakAlpha: 0.18)
    cg.restoreGState()

    // Top subtle satin light sheen on the obsidian squircle
    let sheenGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.09),
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0),
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    cg.drawLinearGradient(
        sheenGrad,
        start: CGPoint(x: cx, y: rect.maxY),
        end: CGPoint(x: cx, y: rect.maxY - rect.height * 0.36),
        options: []
    )
    cg.restoreGState()

    // Whisper-thin luminous rim highlight around squircle
    cg.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.16))
    cg.setLineWidth(max(1.0, s * 0.010))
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
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXECUTABLE_NAME}</string>
${ICON_KEY}
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Gemini Web Studio needs Automation permission to inspect Gemini.app status and coordinate local browser cookie refreshes.</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>StudioSourceRepoPath</key>
    <string>${ROOT_DIR}</string>
    <key>StudioBuildCommit</key>
    <string>${BUILD_COMMIT}</string>
    <key>StudioRemoteURL</key>
    <string>${REMOTE_URL}</string>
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
  codesign --force --options runtime --timestamp=none --sign "$SIGN_IDENTITY" "$APP_DIR" 2>/dev/null \
    || codesign --force --sign "$SIGN_IDENTITY" "$APP_DIR"
fi
codesign --verify --verbose=2 "$APP_DIR"

BUNDLE_SIZE="$(du -sh "$APP_DIR" | awk '{print $1}')"
echo "==> Assembled: $APP_DIR ($BUNDLE_SIZE)"

if [[ "$INSTALL_TO_USER_APPS" == "true" ]]; then
  DEST="$HOME/Applications/$APP_NAME.app"
  mkdir -p "$HOME/Applications"
  STAGING="$HOME/Applications/.${APP_NAME}.staging.app"
  rm -rf "$STAGING"
  ditto "$APP_DIR" "$STAGING"
  rm -rf "$DEST"
  mv "$STAGING" "$DEST"
  codesign --verify --verbose=1 "$DEST"
  echo "==> Installed: $DEST"
fi
