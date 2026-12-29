#!/bin/zsh
# Creates "Raskladka Local Signing", a self-signed code-signing identity, in the
# login keychain. build-app.sh signs with it when it exists, so the app keeps
# the same identity across rebuilds and macOS keeps its Accessibility permission.
#
# It is not an Apple certificate: Gatekeeper still asks colleagues to click
# Open Anyway once. Releases must be built on the Mac that has this identity;
# a different machine (or a new certificate) means everyone re-allows Accessibility.
set -euo pipefail
# macOS's own openssl: `security import` reads what it writes without extra flags.
NAME="Raskladka Local Signing"
KEYCHAIN=~/Library/Keychains/login.keychain-db

if security find-certificate -c "$NAME" $KEYCHAIN >/dev/null 2>&1; then
  echo "$NAME already exists"; exit 0
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
chmod 700 "$TMP"
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
  -config "$TMP/cert.cnf" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
PASS=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -name "$NAME" -out "$TMP/id.p12" -passout pass:"$PASS"
# -T lets codesign use the key without asking each time.
security import "$TMP/id.p12" -k $KEYCHAIN -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "Created $NAME in the login keychain (valid 10 years)"
