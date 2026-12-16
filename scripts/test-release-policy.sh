#!/bin/zsh
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

script_dir=${0:A:h}

expect_refusal() {
    local message
    if message=$(RAM_ALLOW_AD_HOC_BUILD="$1" RAM_EXPECTED_PROJECT_CERT_SHA256="$2" \
        "$script_dir/package-release.sh" 2>&1); then
        print -u2 "Unexpectedly accepted invalid release inputs."
        exit 1
    fi
    if [[ "$message" != *"$3"* ]]; then
        print -u2 "Release packaging did not reject invalid inputs before certificate lookup."
        exit 1
    fi
}

expect_refusal 1 "" "does not allow an ad hoc app signature"
expect_refusal 0 "" "Set RAM_EXPECTED_PROJECT_CERT_SHA256"
expect_refusal 0 "invalid" "lowercase SHA-256 certificate fingerprint"
expect_refusal 0 "$(printf '%064d' 0 | tr '0' 'A')" "lowercase SHA-256 certificate fingerprint"
print "Release signing policy checks passed."
