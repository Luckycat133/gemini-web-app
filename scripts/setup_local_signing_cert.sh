#!/usr/bin/env bash
set -euo pipefail

# Creates a persistent local self-signed Code Signing certificate in the macOS login keychain
# so Gemini Web Studio.app keeps a stable Designated Requirement across rebuilds and in-app updates,
# preventing macOS TCC (Accessibility / Automation / Keychain) permission resets.

CERT_NAME="${1:-Gemini Web Studio Local Signing}"

if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$CERT_NAME\""; then
  echo "✓ Code signing certificate '$CERT_NAME' already exists in your Keychain."
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.cfg" << EOF
[ req ]
distinguished_name = req_dn
x509_extensions = codesign_ext
prompt = no

[ req_dn ]
CN = $CERT_NAME
O = Gemini Web Studio Local

[ codesign_ext ]
basicConstraints = CA:FALSE
keyUsage = digitalSignature
extendedKeyUsage = codeSigning
EOF

echo "==> Generating 10-year local code signing certificate: $CERT_NAME"
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/cert.cfg" 2>/dev/null

P12_PASS_FILE="$TMP_DIR/p12.pass"
(umask 077 && LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32 > "$P12_PASS_FILE")

openssl pkcs12 -export \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -out "$TMP_DIR/cert.p12" \
  -passout "file:$P12_PASS_FILE" 2>/dev/null

echo "==> Importing into login keychain (allow codesign access)..."
P12_PASS="$(<"$P12_PASS_FILE")"
security import "$TMP_DIR/cert.p12" \
  -k "$HOME/Library/Keychains/login.keychain-db" \
  -P "$P12_PASS" \
  -T /usr/bin/codesign
unset P12_PASS

echo "==> Marking certificate as trusted for Code Signing (macOS will ask for your password once)..."
security add-trusted-cert -p codeSign -k "$HOME/Library/Keychains/login.keychain-db" "$TMP_DIR/cert.pem"

echo ""
echo "✓ Done! Verifying available signing identities:"
security find-identity -v -p codesigning | grep -F "$CERT_NAME" || true
echo ""
echo "Next: run ./scripts/bundle_app.sh --install (it auto-detects '$CERT_NAME')."
echo "After approving macOS permissions ONCE for the signed app, future in-app updates will preserve them."
