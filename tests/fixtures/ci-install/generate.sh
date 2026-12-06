#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
packages=(bash zsh git jq gh zip unzip python3 tzdata libdigest-sha-perl procps gpgv)
prefix=mirror.test_ubuntu_dists_noble
work=$(mktemp -d "${TMPDIR:-/tmp}/ci-fixture.XXXXXX")
trap 'gpgconf --homedir "$work/g" --kill all >/dev/null 2>&1 || true; rm -rf -- "$work"' EXIT
mkdir -m 700 "$work/g"
export GNUPGHOME=$work/g

sha256_of() { if command -v sha256sum >/dev/null 2>&1; then sha256sum; else shasum -a 256; fi | awk '{print $1}'; }

for key in trusted attacker; do
	gpg --batch --quiet --pinentry-mode loopback --passphrase '' --quick-generate-key "$key@ci.invalid" default default never
done
gpg --batch --export trusted@ci.invalid >"$here/keyring.gpg"

for p in "${packages[@]}"; do
	printf 'Package: %s\nVersion: 1.0\nArchitecture: amd64\nFilename: pool/main/x/%s/%s_1.0_amd64.deb\nSHA256: %s\n\n' \
		"$p" "$p" "$p" "$(printf 'deb-%s\n' "$p" | sha256_of)"
done >"$here/Packages"
sed "s/$(printf 'deb-zsh\n' | sha256_of)/$(printf 'evil\n' | sha256_of)/" "$here/Packages" >"$here/Packages.tampered"
sed -e '/^Package: zsh$/,/^$/{s/^Version: 1.0$/Version: 0.5/;s/zsh_1.0_amd64/zsh_0.5_amd64/;}' "$here/Packages" >"$here/Packages.old"

release() {
	local codename=${5:-noble} suite=${6:-${5:-noble}}
	{
		printf 'Origin: Test\nSuite: %s\nCodename: %s\n' "$suite" "$codename"
		[[ -z $2 ]] || printf 'Valid-Until: %s\n' "$2"
		printf 'SHA256:\n %s %s main/binary-amd64/Packages\n' "$(sha256_of <"$1")" "$(wc -c <"$1" | tr -d ' ')"
	} >"$work/Release"
	gpg --batch --quiet --yes --pinentry-mode loopback --passphrase '' -u "$3@ci.invalid" --clearsign -o "$4" "$work/Release"
}
release "$here/Packages" '' trusted "$here/InRelease"
release "$here/Packages" 'Thu, 01 Jan 2026 00:00:00 UTC' trusted "$here/InRelease.expired"
release "$here/Packages.tampered" '' attacker "$here/InRelease.attacker"
release "$here/Packages" '' trusted "$here/InRelease.focal" focal
release "$here/Packages" '' trusted "$here/InRelease.codename" focal noble
release "$here/Packages" '' trusted "$here/InRelease.backports" noble noble-backports
release "$here/Packages" '' trusted "$here/InRelease.updates" noble noble-updates
release "$here/Packages.old" '' trusted "$here/InRelease.old"
echo "prefix=$prefix"
