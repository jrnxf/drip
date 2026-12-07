#!/bin/sh
# Makes a new signing certificate for drip releases and gives its key to the release workflow:
#   scripts/signing-certificate.sh [<owner>/<repo>]
#
# Run it from anywhere; it moves to the repository root itself. It:
# 1. makes a self-signed code-signing certificate, "drip code signing", valid for 20 years;
# 2. writes its public part to .github/signing/certificate.pem, which you then commit;
# 3. makes the GitHub environment "release", which only a v* tag may use;
# 4. sets SIGNING_CERTIFICATE_P12 (a base64 .p12) and SIGNING_CERTIFICATE_PASSWORD in it.
# The key goes only to that environment: the script makes it in a temporary folder, never prints
# it, and deletes the folder when it ends.
#
# Only a tag job gets the key. A pull request runs code nobody has reviewed yet, and a job gets
# every secret it names, so a pull request's job names none and signs ad hoc.
#
# A new certificate changes drip's designated requirement, so each Mac asks once more for what it
# allowed drip, such as local network access. Make one only when the key is lost or leaked.
#
# Needs: openssl and gh, logged in with admin rights on the repository.
set -eu

repo="${1:-jrnxf/drip}"
cd "$(dirname "$0")/.."
certificate=.github/signing/certificate.pem

dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
umask 077

openssl req -x509 -newkey rsa:3072 -sha256 -days 7305 -nodes -keyout "$dir/key.pem" \
  -out "$dir/certificate.pem" -subj "/CN=drip code signing/O=jrnxf" \
  -addext "basicConstraints=critical,CA:FALSE" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null

# macOS's security import reads only the older .p12 ciphers, so the .p12 uses 3DES and a SHA-1 MAC.
P12_PASSWORD="$(openssl rand -hex 32)"
export P12_PASSWORD
openssl pkcs12 -export -inkey "$dir/key.pem" -in "$dir/certificate.pem" -name "drip code signing" \
  -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
  -passout env:P12_PASSWORD -out "$dir/signing.p12"

# The .p12 must hold the certificate that gets committed, or the release finds no identity.
want="$(openssl x509 -in "$dir/certificate.pem" -noout -fingerprint -sha1)"
got="$(openssl pkcs12 -in "$dir/signing.p12" -passin env:P12_PASSWORD -nokeys -clcerts 2>/dev/null |
  openssl x509 -noout -fingerprint -sha1)"
if [ "$want" != "$got" ]; then
  echo "The .p12 does not hold the new certificate" >&2
  exit 1
fi

# The environment, with one rule: only a tag named v* may deploy to it.
printf '%s' '{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}' |
  gh api -X PUT "repos/$repo/environments/release" --input - >/dev/null
if ! gh api "repos/$repo/environments/release/deployment-branch-policies" \
  --jq '.branch_policies[] | select(.type == "tag") | .name' | grep -qx 'v\*'; then
  gh api -X POST "repos/$repo/environments/release/deployment-branch-policies" \
    -f name='v*' -f type=tag >/dev/null
fi

base64 < "$dir/signing.p12" | tr -d '\n' | gh secret set SIGNING_CERTIFICATE_P12 --env release --repo "$repo"
printf '%s' "$P12_PASSWORD" | gh secret set SIGNING_CERTIFICATE_PASSWORD --env release --repo "$repo"

cp "$dir/certificate.pem" "$certificate"
echo "New certificate: $(openssl x509 -in "$certificate" -noout -fingerprint -sha1)"
echo "Commit $certificate, and delete any repository-level SIGNING_CERTIFICATE_* secrets."
