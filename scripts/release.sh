#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
ARCH="universal"
VERSION="0.5.5"
PUBLISH="false"
NOTES_FILE=""
DMG_STAGE=""

trap '[[ -n "$DMG_STAGE" && -d "$DMG_STAGE" ]] && rm -rf "$DMG_STAGE"' EXIT

if [[ $# -gt 0 && ! "$1" =~ ^-- ]]; then
  VERSION="${1#v}"
  shift
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --publish) PUBLISH="true"; shift ;;
    --notes-file) NOTES_FILE="$2"; shift 2 ;;
    -h|--help) echo "Usage: $0 [version] [--publish] [--notes-file <path>]"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

TAG="v${VERSION}"
ZIP_NAME="GeminiWebStudio-${TAG}-macos-${ARCH}.zip"
DMG_NAME="GeminiWebStudio-${TAG}-macos-${ARCH}.dmg"
APP_PATH="$DIST_DIR/Gemini Web Studio.app"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
DMG_PATH="$DIST_DIR/$DMG_NAME"
SUMS_PATH="$DIST_DIR/SHA256SUMS.txt"

echo "==> Building release bundle ${TAG} (${ARCH})..."
STUDIO_VERSION="$VERSION" "$ROOT_DIR/scripts/bundle_app.sh" --release --universal
rm -f "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH"

echo "==> Packaging $ZIP_NAME & $DMG_NAME..."
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"
DMG_STAGE="$(mktemp -d)"
cp -R "$APP_PATH" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create -volname "Gemini Web Studio ${TAG}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null

(cd "$DIST_DIR" && shasum -a 256 "$ZIP_NAME" "$DMG_NAME" > SHA256SUMS.txt)
cat "$SUMS_PATH"

if [[ "$PUBLISH" == "true" ]]; then
  echo "==> Publishing GitHub Release ${TAG}..."
  NOTES_ARGS=(--generate-notes)
  [[ -n "$NOTES_FILE" && -f "$NOTES_FILE" ]] && NOTES_ARGS=(--notes-file "$NOTES_FILE")
  gh release create "$TAG" "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH" --title "Gemini Web Studio ${TAG}" "${NOTES_ARGS[@]}"

  TAP_DIR="${HOMEBREW_TAP_DIR:-$(dirname "$ROOT_DIR")/homebrew-tap}"
  if [[ -d "$TAP_DIR/.git" && -f "$TAP_DIR/Casks/gemini-web-studio.rb" ]]; then
    DMG_SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
    python3 -c '
import re, sys
from pathlib import Path
p, ver, sha = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
t = re.sub(r"version \"[^\"]+\"", f"version \"{ver}\"", p.read_text(encoding="utf-8"), count=1)
p.write_text(re.sub(r"sha256 \"[^\"]+\"", f"sha256 \"{sha}\"", t, count=1), encoding="utf-8")
' "$TAP_DIR/Casks/gemini-web-studio.rb" "$VERSION" "$DMG_SHA256"
    git -C "$TAP_DIR" add Casks/gemini-web-studio.rb
    if ! git -C "$TAP_DIR" diff --cached --quiet; then
      git -C "$TAP_DIR" commit -m "chore: bump gemini-web-studio to ${VERSION}"
      git -C "$TAP_DIR" push origin main
    fi
  fi
fi

echo "==> Done: $ZIP_PATH"
