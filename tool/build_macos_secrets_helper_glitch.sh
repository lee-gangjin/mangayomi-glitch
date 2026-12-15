#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
name="Mangayomi Glitch Secrets"
leaf=$(sed -n 's/^leaf=//p' "$root/tool/sign_macos_glitch.sh")
work=$(mktemp -d)
keychain="$work/throwaway.keychain-db"
trap 'security delete-keychain "$keychain" 2>/dev/null || true; rm -rf "$work"' EXIT HUP INT TERM
cd "$root/macos"
xcrun swiftc -O -target arm64-apple-macos12.0 Runner/KeychainSecretStoreGlitch.swift SecretsHelperGlitch/main.swift -o "$work/$name"
codesign --remove-signature "$work/$name"
cp "$work/$name" "$work/unsigned"
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout "$work/key.pem" -out "$work/cert.pem" -days 1 -subj "/CN=throwaway" \
  -addext "keyUsage=critical,digitalSignature" -addext "extendedKeyUsage=critical,codeSigning" 2> /dev/null
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -out "$work/cert.p12" -passout pass:throwaway
security create-keychain -p throwaway "$keychain"
security unlock-keychain -p throwaway "$keychain"
security import "$work/cert.p12" -k "$keychain" -P throwaway -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k throwaway "$keychain" > /dev/null
throwaway=$(/usr/bin/openssl x509 -in "$work/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')
codesign --force --sign "$throwaway" --keychain "$keychain" \
  -r="designated => identifier \"$name\" and certificate leaf = H\"$leaf\"" "$work/$name"
cdhash=$(codesign -dvvv "$work/$name" 2>&1 | sed -n 's/^CDHash=//p')
sources=$(cat Runner/KeychainSecretStoreGlitch.swift SecretsHelperGlitch/main.swift | shasum -a 256 | cut -c1-64)
test ${#cdhash} = 40
cp "$work/unsigned" "SecretsHelperGlitch/$name"
sed -i '' "s/^helper_sources=.*/helper_sources=$sources/; s/^helper_cdhash=.*/helper_cdhash=$cdhash/" "$root/tool/sign_macos_glitch.sh"
echo "helper rebuilt: sources $sources, cdhash $cdhash"
