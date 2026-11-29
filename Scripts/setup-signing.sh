#!/usr/bin/env bash
# Creates Brim's code-signing identity: a self-signed certificate kept in its own
# keychain in ~/.brim-signing (nothing is added to your login keychain).
#
# Why: macOS remembers permissions like Screen Recording and Accessibility by the app's
# signature. An ad hoc signature changes with every build, so each rebuild or update
# silently loses them. Every build signed with this certificate keeps the same
# designated requirement, so the permissions stick.
#
#   ./Scripts/setup-signing.sh             # once per Mac; build-app.sh then uses it
#   ./Scripts/setup-signing.sh --github    # also upload it to the repo's Actions secrets
#
# Release builds on GitHub Actions use the same certificate, from two repository
# secrets: BRIM_SIGNING_P12 (the identity, base64) and BRIM_SIGNING_PASSWORD.
set -euo pipefail

DIR="${BRIM_SIGNING_DIR:-$HOME/.brim-signing}"
NAME="Brim Code Signing"
KEYCHAIN="$DIR/brim-signing.keychain-db"

mkdir -p "$DIR"
chmod 700 "$DIR"
cd "$DIR"

if [[ ! -f cert.pem ]]; then
  echo "▸ Creating a self-signed code-signing certificate"
  cat > cert.cnf <<EOF
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = $NAME
O = Brim
[v3]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF
  # Twenty years: the certificate's hash is part of every build's identity.
  /usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 7300 -config cert.cnf \
    -keyout key.pem -out cert.pem 2>/dev/null
  chmod 600 key.pem
  /usr/bin/openssl rand -base64 24 | tr -d '\n' > p12-password
  /usr/bin/openssl pkcs12 -export -inkey key.pem -in cert.pem -name "$NAME" \
    -out brim-signing.p12 -passout file:p12-password
  base64 -i brim-signing.p12 | tr -d '\n' > brim-signing.p12.base64
  chmod 600 p12-password brim-signing.p12 brim-signing.p12.base64
fi

if [[ ! -f "$KEYCHAIN" ]]; then
  echo "▸ Creating the signing keychain"
  /usr/bin/openssl rand -base64 24 | tr -d '\n' > keychain-password
  chmod 600 keychain-password
  security create-keychain -p "$(cat keychain-password)" "$KEYCHAIN"
  security set-keychain-settings "$KEYCHAIN" # never locks on its own
  security unlock-keychain -p "$(cat keychain-password)" "$KEYCHAIN"
  security import brim-signing.p12 -k "$KEYCHAIN" -P "$(cat p12-password)" -T /usr/bin/codesign -f pkcs12 >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$(cat keychain-password)" "$KEYCHAIN" >/dev/null
fi

/usr/bin/openssl x509 -in cert.pem -noout -fingerprint -sha1 | sed 's/.*=//; s/://g' > identity
echo "✓ Signing identity $(cat identity) in $KEYCHAIN"

if [[ "${1:-}" == "--github" ]]; then
  REPO="${BRIM_REPO:-Jenesh11/Brim}"
  echo "▸ Uploading it to $REPO's Actions secrets"
  gh secret set BRIM_SIGNING_P12 --repo "$REPO" < brim-signing.p12.base64
  gh secret set BRIM_SIGNING_PASSWORD --repo "$REPO" < p12-password
  echo "✓ Releases built on GitHub Actions now share this identity"
fi
