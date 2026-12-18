#!/bin/zsh
# Copy the original local signing identity into its own keychain once.
set -euo pipefail
umask 077
cd "${0:A:h}"

keychain="$HOME/Library/Keychains/sift-signing.keychain-db"
identity=FA92DA72F49A6224A9762A9E7742EA9E879A5238
scratch=$(mktemp -d "${TMPDIR:-/tmp}/sift-signing.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT

if [[ ! -e "$keychain" ]]; then
    /usr/bin/clang -Wno-deprecated-declarations -framework Security -framework CoreFoundation \
        tools/migrate-signing.c -o "$scratch/sift-signing"
    echo 'If macOS asks, enter the login keychain password in its dialog and click Allow for Sift Local Signing.'
    "$scratch/sift-signing" "$HOME/Library/Keychains/login.keychain-db" "$keychain" "$identity"
fi

chmod 600 "$keychain"
/usr/bin/security unlock-keychain -p '' "$keychain"
if ! /usr/bin/security find-identity -p codesigning "$keychain" | grep -q "$identity"; then
    echo 'The dedicated keychain does not contain the original Sift signing identity.' >&2
    exit 1
fi
/usr/bin/security set-key-partition-list -S 'apple-tool:,apple:,codesign:' -k '' -s -t private "$keychain" >/dev/null
/usr/bin/security set-keychain-settings "$keychain"
cp /usr/bin/true "$scratch/signing-probe"
probe() {
    /usr/bin/perl -e 'alarm 15; exec @ARGV or die $!' /usr/bin/codesign \
        --dryrun --force "$@" "$scratch/signing-probe" </dev/null
}
probe --sign "$identity" --keychain "$keychain"

# Put the dedicated copy first for callers that sign by name. Keep the login keychain and all other entries.
entries=$(/usr/bin/security list-keychains -d user)
original=()
while IFS= read -r entry; do
    [[ "$entry" =~ '^ *"(.*)"$' ]] || continue
    original+=("$match[1]")
done <<< "$entries"
others=("${(@)original:#$keychain}")
if [[ "${original[1]:-}" != "$keychain" ]]; then
    /usr/bin/security list-keychains -d user -s "$keychain" "${others[@]}"
fi
if ! probe --sign 'Sift Local Signing'; then
    /usr/bin/security list-keychains -d user -s "${original[@]}"
    echo 'The dedicated keychain signed successfully, but name lookup could not sign.' >&2
    exit 1
fi

# Make name-based signing available at login, before the first Sift build.
agent=com.dashaan.sift-signing
agents="$HOME/Library/LaunchAgents"
domain="gui/$(id -u)"
mkdir -p "$agents"
install -m 644 "tools/$agent.plist" "$agents/$agent.plist"
if ! /bin/launchctl print "$domain/$agent" >/dev/null 2>&1; then
    /bin/launchctl bootstrap "$domain" "$agents/$agent.plist"
fi
echo 'Sift Local Signing verified by certificate and by name.'
