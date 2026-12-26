#!/usr/bin/env bash
set -euo pipefail

# Build, package (.zip + .dmg + SHA256SUMS.txt), and optionally publish a GitHub Release
# for Gemini Web Studio so in-app SHA-256 verified hot-updates work automatically.
#
# Usage:
#   ./scripts/release.sh [version] [--publish] [--notes-file <path>]

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
ARCH="universal"
VERSION="0.5.3"
PUBLISH="false"
NOTES_FILE=""

if [[ $# -gt 0 && ! "$1" =~ ^-- ]]; then
  VERSION="${1#v}"
  shift
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --publish)
      PUBLISH="true"
      shift
      ;;
    --notes-file)
      NOTES_FILE="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [version] [--publish] [--notes-file <path>]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

TAG="v${VERSION}"
ZIP_NAME="GeminiWebStudio-${TAG}-macos-${ARCH}.zip"
DMG_NAME="GeminiWebStudio-${TAG}-macos-${ARCH}.dmg"

echo "==> Building release bundle ${TAG} (${ARCH})..."
STUDIO_VERSION="$VERSION" "$ROOT_DIR/scripts/bundle_app.sh" --release --universal

APP_PATH="$DIST_DIR/Gemini Web Studio.app"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
DMG_PATH="$DIST_DIR/$DMG_NAME"
SUMS_PATH="$DIST_DIR/SHA256SUMS.txt"

rm -f "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH"

echo "==> Packaging $ZIP_NAME..."
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

DMG_STAGE=""
cleanup_release_stage() {
  if [[ -n "$DMG_STAGE" && -d "$DMG_STAGE" ]]; then
    rm -rf "$DMG_STAGE"
  fi
}
trap cleanup_release_stage EXIT

echo "==> Packaging $DMG_NAME..."
DMG_STAGE="$(mktemp -d)"
cp -R "$APP_PATH" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create -volname "Gemini Web Studio ${TAG}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null

echo "==> Generating SHA256SUMS.txt..."
(
  cd "$DIST_DIR"
  shasum -a 256 "$ZIP_NAME" "$DMG_NAME" > SHA256SUMS.txt
)
cat "$SUMS_PATH"

if [[ "$PUBLISH" == "true" ]]; then
  echo "==> Publishing GitHub Release ${TAG}..."
  if [[ -n "$NOTES_FILE" && -f "$NOTES_FILE" ]]; then
    gh release create "$TAG" "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH" \
      --title "Gemini Web Studio ${TAG}" \
      --notes-file "$NOTES_FILE"
  else
    gh release create "$TAG" "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH" \
      --title "Gemini Web Studio ${TAG}" \
      --generate-notes
  fi

  TAP_DIR="${HOMEBREW_TAP_DIR:-$(dirname "$ROOT_DIR")/homebrew-tap}"
  if [[ -d "$TAP_DIR/.git" && -f "$TAP_DIR/Casks/gemini-web-studio.rb" ]]; then
    DMG_SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
    echo "==> Updating Homebrew Cask tap ($TAP_DIR) to ${VERSION} (${DMG_SHA256})..."
    python3 - "$TAP_DIR/Casks/gemini-web-studio.rb" "$VERSION" "$DMG_SHA256" << 'PY'
import re, sys
from pathlib import Path
cask_path, version, sha = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
text = cask_path.read_text(encoding="utf-8")
text = re.sub(r'version "[^"]+"', f'version "{version}"', text, count=1)
text = re.sub(r'sha256 "[^"]+"', f'sha256 "{sha}"', text, count=1)
cask_path.write_text(text, encoding="utf-8")
PY
    git -C "$TAP_DIR" add Casks/gemini-web-studio.rb
    if ! git -C "$TAP_DIR" diff --cached --quiet; then
      git -C "$TAP_DIR" commit -m "chore: bump gemini-web-studio to ${VERSION}"
      git -C "$TAP_DIR" push origin main
    fi
  fi
fi

echo "==> Done: $ZIP_PATH"
