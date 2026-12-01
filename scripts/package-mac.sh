#!/usr/bin/env bash
#
# Build the Mac release archive: a universal Sdtty (Apple silicon and Intel),
# the call database, and the manuals, ready to unpack and run.
#
# Builds Sdtty with makefile.mac in a copy of src/, for both architectures at
# once, and for macOS 11 or later. Checks the architectures, the minimum macOS
# version, and that it needs only libraries that are part of macOS. Then runs
# it from the unpacked archive the way a caller would: without -db, so that it
# must find sd_calls.dat beside it. When the Mac can also run the other
# architecture (an Apple silicon Mac with Rosetta), it runs that one too, and
# checks that it builds the same sd_calls.dat.
#
# The binary isn't signed with a Developer ID or notarized, so macOS refuses
# to open it when it was downloaded with a web browser, until the download
# flag is cleared (see the README.txt it writes).
#
# Usage:
#   scripts/package-mac.sh [options]
#
# Options:
#   -m, --manuals DIR    The built manuals to include, as scripts/build-docs.sh
#                        leaves them in .build/docs/output (default: that
#                        directory; it must exist)
#   -t, --tag TAG        The release tag (v39.87). The archive is named for it,
#                        and the build fails unless Sdtty reports the same
#                        version. Without it, the archive is named for Sdtty's
#                        version and the commit (39.87-1a2b3c4).
#   -o, --out DIR        Where to write the archive (default: .build/release)
#   -h, --help           Show this help
#
# Environment:
#   MACOSX_DEPLOYMENT_TARGET   The oldest macOS to support (default: 11.0, the
#                              first to run on Apple silicon)
#
# Writes <out>/sd-<version>-macos-universal.tar.gz, and prints its path as the
# last line of output.

set -euo pipefail

# shellcheck source=package-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/package-lib.sh"

PACKAGE_NAME=package-mac
MAKEFILE=makefile.mac
ARCHS=(arm64 x86_64)
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-11.0}"

platform_option() {
    return 1
}

package_readme_platform() {
    cat << EOF
Sd $SD_VERSION for macOS (Apple silicon and Intel)

Sd is a square dance caller's helper. This archive holds Sdtty, the version
that runs in a terminal, ready to run on any Mac with macOS
$MACOSX_DEPLOYMENT_TARGET or later. It doesn't need anything else installed.
EOF
}

package_readme_extra() {
    cat << EOF
This Sdtty isn't signed by Apple. If you downloaded the archive with a web
browser, macOS refuses to open it, saying that it can't verify sdtty or its
developer. To allow it, run this in this directory, then start Sdtty again:

    xattr -d com.apple.quarantine sdtty
EOF
}

package_parse_args "$@"

[[ "$(uname -s)" == Darwin ]] || package_fail "this script builds the Mac archive, and must run on macOS"
require_tool lipo "Install the Xcode command-line tools (xcode-select --install)." || exit 1
require_tool otool "Install the Xcode command-line tools (xcode-select --install)." || exit 1

package_prepare

arch_flags=()
for a in "${ARCHS[@]}"; do
    arch_flags+=(-arch "$a")
done
# Both architectures in each compile and link. mkcalls is universal too, so it
# runs here to build sd_calls.dat, whichever Mac this is.
package_build CC="c++ ${arch_flags[*]}"
bin="$WORK/src/sdtty"

# Both architectures.
archs=$(lipo -archs "$bin")
for a in "${ARCHS[@]}"; do
    [[ " $archs " == *" $a "* ]] || package_fail "sdtty is for $archs, without $a"
done

# The oldest macOS it runs on, in each architecture.
minos=$(otool -arch all -l "$bin" | awk '$1 == "minos" { print $2 }' | sort -u | tr '\n' ' ')
[[ "$minos" == "$MACOSX_DEPLOYMENT_TARGET " ]] ||
    package_fail "sdtty needs macOS $minos, not $MACOSX_DEPLOYMENT_TARGET"

# Only libraries that every Mac has.
libs=$(otool -arch all -L "$bin" | awk '/^\t/ { print $1 }' | sort -u)
others=$(grep -v -e '^/usr/lib/' -e '^/System/Library/' <<< "$libs" || true)
[[ -z "$others" ]] || package_fail "sdtty needs libraries that aren't part of macOS:
$others"

# Left as the linker wrote it: the makefile builds without debug information,
# so stripping would save little.

package_version
package_stage macos-universal

native=$(uname -m)
package_run_archived ||
    package_fail "the archived sdtty could not start a sequence; its output is above"
package_say "the archived sdtty runs here ($native)"

for a in "${ARCHS[@]}"; do
    [[ "$a" == "$native" ]] && continue
    if ! arch "-$a" /usr/bin/true 2> /dev/null; then
        package_say "this Mac can't run $a, so the $a Sdtty isn't tested"
        continue
    fi
    package_run_archived arch "-$a" ||
        package_fail "the archived $a sdtty could not start a sequence; its output is above"
    package_say "the archived sdtty runs here as $a"

    # The two architectures should write the same database, since the archive
    # has only one.
    db="$WORK/db-$a"
    rm -rf "$db"
    mkdir -p "$db"
    cp "$WORK/src/mkcalls" "$WORK/src/sd_calls.txt" "$db/"
    (cd "$db" && arch "-$a" ./mkcalls ./sd_calls.txt > mkcalls.log 2>&1) ||
        package_fail "the $a mkcalls stopped with an error; see ${db#"$PROJECT_ROOT"/}/mkcalls.log"
    cmp -s "$db/sd_calls.dat" "$WORK/src/sd_calls.dat" ||
        package_fail "the $a mkcalls writes a different sd_calls.dat from the $native one"
    package_say "the $a mkcalls writes the same sd_calls.dat"
done

package_archive
