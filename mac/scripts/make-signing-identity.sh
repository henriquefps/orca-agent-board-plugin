#!/usr/bin/env bash
# Creates, once, a self-signed code-signing identity named "Agent Board Local Signing" in your login keychain.
# build-app.sh signs the app with it, so every build keeps the same identity (designated requirement) and the
# Keychain items the app saves (its OrcaLink pairings) stay readable after an update without a prompt.
#
# It is local to this Mac: not an Apple Developer identity, not trusted by anyone else, and good only for apps you
# build yourself. Running it again does nothing when the identity exists. --force replaces it (the app then asks
# once for each saved pairing, or you pair again).
#
# The private key is made in a private temporary folder, imported, and the folder is deleted. Only
# /usr/bin/codesign is allowed to use the key without asking.
set -euo pipefail
NAME="Agent Board Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
OPENSSL=/usr/bin/openssl   # macOS's own LibreSSL: its PKCS#12 files import into the Keychain as they are
FORCE=0
[[ "${1:-}" == "--force" ]] && FORCE=1

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  if [[ $FORCE == 0 ]]; then
    echo "\"$NAME\" is already in the login keychain; nothing to do."
    exit 0
  fi
  echo "Replacing \"$NAME\"…"
  while security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; do
    security delete-identity -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1 || security delete-certificate -c "$NAME" "$KEYCHAIN" >/dev/null
  done
fi

umask 077
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/req.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
O = Agent Board (local build)
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 -config "$TMP/req.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
PASS="$("$OPENSSL" rand -hex 16)"
"$OPENSSL" pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" -out "$TMP/id.p12" -passout "pass:$PASS"
security import "$TMP/id.p12" -k "$KEYCHAIN" -f pkcs12 -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "Created \"$NAME\" in the login keychain."
echo "The first build may ask once whether codesign can use the key: choose Always Allow."
