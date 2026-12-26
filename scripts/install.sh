#!/usr/bin/env bash
set -euo pipefail

# Download, SHA-256 verify, and install/upgrade Gemini Web Studio.app into ~/Applications (macOS Apple Silicon).
REPO="Luckycat133/gemini-web-app"
INSTALL_DIR="${GEMINI_STUDIO_INSTALL_DIR:-$HOME/Applications}"
APP_NAME="Gemini Web Studio.app"
DRY_RUN="false"

if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN="true"
fi

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: Gemini Web Studio is a native macOS 14+ application." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Checking latest release of $REPO..."
RELEASE_JSON="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest")"
ZIP_URL="$(printf '%s' "$RELEASE_JSON" | grep -oE "https://github\.com/$REPO/releases/download/[^\"]+-macos-universal\.zip" | head -n 1 || true)"
if [[ -z "$ZIP_URL" ]]; then
  ZIP_URL="$(printf '%s' "$RELEASE_JSON" | grep -oE "https://github\.com/$REPO/releases/download/[^\"]+-macos-arm64\.zip" | head -n 1 || true)"
fi
SUM_URL="$(printf '%s' "$RELEASE_JSON" | grep -oE "https://github\.com/$REPO/releases/download/[^\"]+/SHA256SUMS\.txt" | head -n 1)"

if [[ -z "$ZIP_URL" || -z "$SUM_URL" ]]; then
  echo "Error: Could not resolve latest macOS release archive or SHA256SUMS.txt." >&2
  exit 1
fi

ZIP_NAME="$(basename "$ZIP_URL")"
echo "==> Downloading $ZIP_NAME..."
curl -fSL "$ZIP_URL" -o "$TMP_DIR/$ZIP_NAME"
curl -fsSL "$SUM_URL" -o "$TMP_DIR/SHA256SUMS.txt"

echo "==> Verifying SHA-256 checksum..."
EXPECTED_LINE="$(awk -v name="$ZIP_NAME" '$1 ~ /^[0-9a-fA-F]{64}$/ && ($2 == name || $2 == "*" name) { print; exit }' "$TMP_DIR/SHA256SUMS.txt")"
if [[ -z "$EXPECTED_LINE" ]]; then
  echo "Error: No SHA-256 entry found for $ZIP_NAME in SHA256SUMS.txt." >&2
  exit 1
fi
(cd "$TMP_DIR" && printf '%s\n' "$EXPECTED_LINE" | shasum -a 256 -c -)

echo "==> Extracting $APP_NAME..."
ditto -x -k "$TMP_DIR/$ZIP_NAME" "$TMP_DIR/extracted"

if [[ ! -d "$TMP_DIR/extracted/$APP_NAME" ]]; then
  echo "Error: Expected $APP_NAME inside archive." >&2
  exit 1
fi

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
