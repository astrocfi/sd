#!/usr/bin/env bash
#
# Build the Linux release archive: a static Sdtty for x86-64, the call
# database, and the manuals, ready to unpack and run.
#
# Builds Sdtty with makefile.linux64 in a copy of src/. Checks that the binary
# is statically linked, so that it runs on any x86-64 distribution, then runs
# it from the unpacked archive the way a caller would: without -db, so that it
# must find sd_calls.dat beside it.
#
# Usage:
#   scripts/package-linux.sh [options]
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
#   --test-image IMAGE   Also run the archived Sdtty in this container image
#                        (debian:oldstable, say), with docker
#   -h, --help           Show this help
#
# Writes <out>/sd-<version>-linux-x86_64.tar.gz, and prints its path as the
# last line of output.

set -euo pipefail

# shellcheck source=package-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/package-lib.sh"

PACKAGE_NAME=package-linux
MAKEFILE=makefile.linux64
TEST_IMAGE=""

platform_option() {
    case "$1" in
        --test-image)
            TEST_IMAGE="${2:?--test-image needs an image}"
            PACKAGE_SHIFT=2
            ;;
        *) return 1 ;;
    esac
}

package_readme_platform() {
    cat << EOF
Sd $SD_VERSION for Linux (x86-64)

Sd is a square dance caller's helper. This archive holds Sdtty, the version
that runs in a terminal, ready to run on any x86-64 Linux system. It doesn't
need any libraries.
EOF
}

package_parse_args "$@"

[[ "$(uname -s)" == Linux ]] || package_fail "this script builds the Linux archive, and must run on Linux"
case "$(uname -m)" in
    x86_64 | amd64) ;;
    *) package_fail "$MAKEFILE builds for x86-64, and this machine is $(uname -m)" ;;
esac
require_tool ldd "Install glibc's ldd." || exit 1
[[ -z "$TEST_IMAGE" ]] || require_tool docker "Install docker, or leave out --test-image." || exit 1

package_prepare
# shellcheck disable=SC2119 # The makefile needs no extra arguments.
package_build

# A static binary runs whatever the caller's glibc version. Older ldd says
# "not a dynamic executable"; a static PIE gets "statically linked".
linkage=$(ldd "$WORK/src/sdtty" 2>&1 || true)
if ! grep -q -e 'not a dynamic executable' -e 'statically linked' <<< "$linkage"; then
    package_fail "sdtty is dynamically linked:
$linkage"
fi
strip "$WORK/src/sdtty"

package_version
package_stage linux-x86_64

package_run_archived ||
    package_fail "the archived sdtty could not start a sequence; its output is above"
package_say "the archived sdtty runs here"
if [[ -n "$TEST_IMAGE" ]]; then
    package_run_archived docker run --rm -i --user "$(id -u):$(id -g)" \
        -v "$RUN_DIR:/sd" -w /sd "$TEST_IMAGE" ||
        package_fail "the archived sdtty could not start a sequence in $TEST_IMAGE; its output is above"
    package_say "the archived sdtty runs in $TEST_IMAGE"
fi

package_archive
