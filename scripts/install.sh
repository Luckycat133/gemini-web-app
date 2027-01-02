#!/usr/bin/env bash
set -euo pipefail

REPO="Luckycat133/gemini-web-app"
INSTALL_DIR="${GEMINI_STUDIO_INSTALL_DIR:-$HOME/Applications}"
APP_NAME="Gemini Web Studio.app"
DRY_RUN="$([[ "${1:-}" == "--dry-run" ]] && echo true || echo false)"

[[ "$(uname -s)" == "Darwin" ]] || { echo "Error: Gemini Web Studio is a native macOS 14+ application." >&2; exit 1; }

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Checking latest release of $REPO..."
RELEASE_JSON="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest")"
ZIP_URL="$(printf '%s' "$RELEASE_JSON" | grep -oE "https://github\.com/$REPO/releases/download/[^\"]+-macos-(universal|arm64)\.zip" | head -n 1 || true)"
SUM_URL="$(printf '%s' "$RELEASE_JSON" | grep -oE "https://github\.com/$REPO/releases/download/[^\"]+/SHA256SUMS\.txt" | head -n 1 || true)"
[[ -n "$ZIP_URL" && -n "$SUM_URL" ]] || { echo "Error: Could not resolve latest macOS release archive or SHA256SUMS.txt." >&2; exit 1; }

ZIP_NAME="$(basename "$ZIP_URL")"
echo "==> Downloading $ZIP_NAME..."
curl -fSL "$ZIP_URL" -o "$TMP_DIR/$ZIP_NAME"
curl -fsSL "$SUM_URL" -o "$TMP_DIR/SHA256SUMS.txt"

EXPECTED_LINE="$(awk -v name="$ZIP_NAME" '$1 ~ /^[0-9a-fA-F]{64}$/ && ($2 == name || $2 == "*" name) { print; exit }' "$TMP_DIR/SHA256SUMS.txt")"
[[ -n "$EXPECTED_LINE" ]] || { echo "Error: No SHA-256 entry found for $ZIP_NAME in SHA256SUMS.txt." >&2; exit 1; }
(cd "$TMP_DIR" && printf '%s\n' "$EXPECTED_LINE" | shasum -a 256 -c -)

ditto -x -k "$TMP_DIR/$ZIP_NAME" "$TMP_DIR/extracted"
[[ -d "$TMP_DIR/extracted/$APP_NAME" ]] || { echo "Error: Expected $APP_NAME inside archive." >&2; exit 1; }

if [[ "$DRY_RUN" == "true" ]]; then
  echo "==> Dry run OK: verified $ZIP_NAME and extracted $APP_NAME."
  exit 0
fi

mkdir -p "$INSTALL_DIR"
STAGING="$INSTALL_DIR/.${APP_NAME}.staging"
DEST="$INSTALL_DIR/$APP_NAME"
rm -rf "$STAGING"
mv "$TMP_DIR/extracted/$APP_NAME" "$STAGING"
rm -rf "$DEST"
mv "$STAGING" "$DEST"
echo "==> Installed: $DEST"
open "$DEST"
