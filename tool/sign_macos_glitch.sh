#!/bin/sh
set -eu
app=$1
leaf=ca2f40aaf6c1da068a753f8ebedbbe7ff2734830
helper_sources=bcee9bd6de07e3a46f163f94a3a8bef80dfc7ca4b623e5355c6cc467005d6b40
helper_cdhash=a913ded48d76f2b86788a0ca43699fe5a30a53cc
test -d "$app/Contents"
root=$(cd "$(dirname "$0")/.." && pwd)
if [ "$(cd "$root/macos" && cat Runner/KeychainSecretStoreGlitch.swift SecretsHelperGlitch/main.swift | shasum -a 256 | cut -c1-64)" != "$helper_sources" ]; then
  echo "macOS signing: the keychain helper sources changed but the stored helper did not. A new helper makes every Mac user see the keychain prompt once. If that is intended, run: sh tool/build_macos_secrets_helper_glitch.sh"
  exit 1
fi
if [ -z "${MACOS_SIGN_P12_BASE64:-}" ] || [ -z "${MACOS_SIGN_P12_PASSWORD:-}" ]; then
  if [ -n "${CI_COMMIT_TAG:-}" ]; then echo "macOS signing: certificate variables not set on a tag pipeline"; exit 1; fi
  echo "macOS signing: certificate variables not set, the app stays ad-hoc signed"
  exit 0
fi
grep -q "let leaf = \"$leaf\"" "$root/macos/SecretsHelperGlitch/main.swift"
helper="$app/Contents/MacOS/Mangayomi Glitch Secrets"
cp "$root/macos/SecretsHelperGlitch/Mangayomi Glitch Secrets" "$helper"
work=$(mktemp -d)
keychain="$work/sign.keychain-db"
trap 'security delete-keychain "$keychain" 2>/dev/null || true; rm -rf "$work"' EXIT HUP INT TERM
echo "$MACOS_SIGN_P12_BASE64" | base64 -d > "$work/sign.p12"
security create-keychain -p "$MACOS_SIGN_P12_PASSWORD" "$keychain"
security set-keychain-settings "$keychain"
security unlock-keychain -p "$MACOS_SIGN_P12_PASSWORD" "$keychain"
security import "$work/sign.p12" -k "$keychain" -P "$MACOS_SIGN_P12_PASSWORD" -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$MACOS_SIGN_P12_PASSWORD" "$keychain" > /dev/null
codesign --force --deep --preserve-metadata=identifier,entitlements --sign "$leaf" --keychain "$keychain" "$app"
codesign --verify --deep --strict "$app"
codesign -d -r- "$app" 2>&1 | grep -i "designated => identifier \"me.espr.mangayomi\" and certificate leaf = H\"$leaf\""
if ! codesign -dvvv "$helper" 2>&1 | grep -x "CDHash=$helper_cdhash"; then
  echo "macOS signing: the keychain helper cdhash is not $helper_cdhash"
  exit 1
fi
