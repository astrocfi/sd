#!/usr/bin/env bash
#
# Build the Linux release archive: a static Sdtty, the call database, and the
# manuals, ready to unpack and run.
#
# Builds Sdtty with makefile.linux64 in a copy of src/, so that a build already
# in src/ (perhaps with another makefile) neither affects it nor is disturbed.
# Checks that the binary is statically linked, so that it runs on any x86-64
# distribution, then runs it from the unpacked archive the way a caller would:
# without -db, so that it must find sd_calls.dat beside it.
#
# Usage:
#   scripts/package-release.sh [options]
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
# Writes <out>/sd-<version>-linux-<machine>.tar.gz, and prints its path as the
# last line of output.

set -euo pipefail

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_checks_conf

usage() {
    sed -n '3,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

MANUALS="$BUILD_ROOT/docs/output"
TAG=""
OUT="$BUILD_ROOT/release"
TEST_IMAGE=""
MAKEFILE=makefile.linux64

while [[ $# -gt 0 ]]; do
    case "$1" in
        -m | --manuals)
            MANUALS="${2:?--manuals needs a directory}"
            shift 2
            ;;
        -t | --tag)
            TAG="${2:?--tag needs a tag}"
            shift 2
            ;;
        -o | --out)
            OUT="${2:?--out needs a directory}"
            shift 2
            ;;
        --test-image)
            TEST_IMAGE="${2:?--test-image needs an image}"
            shift 2
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown option $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

fail() {
    echo "package-release: FAILED -- $*" >&2
    exit 1
}

[[ "$(uname -s)" == Linux ]] || fail "this script builds the Linux archive, and must run on Linux"
[[ -z "$TAG" || "$TAG" =~ ^v[0-9]+\.[0-9]+$ ]] || fail "the tag must look like v39.87, not '$TAG'"
[[ -d "$MANUALS" ]] || fail "no manuals in $MANUALS; run scripts/build-docs.sh first, or give --manuals"
require_tool make "Install make and a C++ compiler."
require_tool ldd "Install glibc's ldd."
[[ -z "$TEST_IMAGE" ]] || require_tool docker "Install docker, or leave out --test-image."

case "$(uname -m)" in
    x86_64 | amd64) machine=x86_64 ;;
    *) fail "makefile.linux64 builds for x86-64, and this machine is $(uname -m)" ;;
esac

ensure_build_dir "$OUT"
WORK="$OUT/work"
rm -rf "$WORK"
mkdir -p "$WORK/src"

# Build in a copy of the tracked sources.
mapfile -t src_files < <(list_files 'src/*')
for f in "${src_files[@]}"; do
    cp "$PROJECT_ROOT/$f" "$WORK/src/"
done
jobs=$(getconf _NPROCESSORS_ONLN 2> /dev/null || echo 2)
echo "package-release: building Sdtty with $MAKEFILE"
if ! (cd "$WORK/src" && make -j "$jobs" -f "$MAKEFILE" sdtty sd_calls.dat > ../build.log 2>&1); then
    tail -40 "$WORK/build.log" >&2
    fail "make stopped with an error; the end of its output is above"
fi

# A static binary runs whatever the caller's glibc version. Older ldd says
# "not a dynamic executable"; a static PIE gets "statically linked".
linkage=$(ldd "$WORK/src/sdtty" 2>&1 || true)
if ! grep -q -e 'not a dynamic executable' -e 'statically linked' <<< "$linkage"; then
    fail "sdtty is dynamically linked:
$linkage"
fi
strip "$WORK/src/sdtty"

# Sdtty's first line of -help is "Sd version 39.87 : ui1.13tty".
sd_version=$("$WORK/src/sdtty" -help 2>&1 | head -1 | awk '$1 == "Sd" && $2 == "version" { print $3 }')
[[ -n "$sd_version" ]] || fail "could not read the version from sdtty -help"
if [[ -n "$TAG" ]]; then
    [[ "${TAG#v}" == "$sd_version" ]] ||
        fail "the tag is $TAG, but Sdtty reports version $sd_version; update the version in the source, or tag the right commit"
    version="$sd_version"
else
    commit=$(git -C "$PROJECT_ROOT" rev-parse --short=7 HEAD)
    version="$sd_version-$commit"
fi

name="sd-$version-linux-$machine"
STAGE="$WORK/$name"
mkdir -p "$STAGE/doc"
cp "$WORK/src/sdtty" "$WORK/src/sd_calls.dat" "$STAGE/"
cp "$PROJECT_ROOT/LICENSE" "$PROJECT_ROOT/README.md" "$STAGE/"
# The manuals in every format but PostScript, which the PDF replaces.
find "$MANUALS" -maxdepth 1 -type f ! -name '*.ps' -exec cp {} "$STAGE/doc/" \;
[[ -f "$STAGE/doc/sd_doc.html" ]] || fail "$MANUALS has no sd_doc.html; build all the manuals first"

cat > "$STAGE/README.txt" << EOF
Sd $sd_version for Linux (x86-64)

Sd is a square dance caller's helper. This archive holds Sdtty, the version
that runs in a terminal, ready to run on any x86-64 Linux system. It doesn't
need any libraries.

To start it, run it from this directory, giving the level:

    cd $name
    ./sdtty c4

Sdtty reads its call database, sd_calls.dat, from the current directory. To
run it from elsewhere, give the database's path:

    /path/to/$name/sdtty -db /path/to/$name/sd_calls.dat c4

The manuals are in doc/: start with sd_doc.html (also as sd_doc.pdf and
sd_doc.txt). Release notes are in relnotes.html.

Sd is free software under the GNU General Public License, version 2 or later;
see LICENSE. The source is at https://github.com/astrocfi/sd, and each release
there includes the source it was built from.
EOF

# Run it as a caller would: from the unpacked directory, without -db. Each run
# gets a fresh copy, since Sdtty writes its sequence file there.
# run_archived [IMAGE]
run_archived() {
    local image="${1:-}" dir="$WORK/run/$name" transcript
    rm -rf "$WORK/run"
    mkdir -p "$WORK/run"
    cp -r "$STAGE" "$WORK/run/"
    local sdtty_args=(c4 -diagnostic -no_console -no_graphics -no_color)
    if [[ -z "$image" ]]; then
        transcript=$(cd "$dir" && printf 'heads start\nquit\ny\n' |
            ./sdtty "${sdtty_args[@]}" 2>&1) || true
    else
        transcript=$(printf 'heads start\nquit\ny\n' |
            docker run --rm -i --user "$(id -u):$(id -g)" -v "$dir:/sd" -w /sd "$image" \
                ./sdtty "${sdtty_args[@]}" 2>&1) || true
    fi
    if ! grep -q '^HEADS' <<< "$transcript"; then
        printf '%s\n' "$transcript" >&2
        return 1
    fi
}

run_archived || fail "the archived sdtty could not start a sequence; its output is above"
echo "package-release: the archived sdtty runs here"
if [[ -n "$TEST_IMAGE" ]]; then
    run_archived "$TEST_IMAGE" ||
        fail "the archived sdtty could not start a sequence in $TEST_IMAGE; its output is above"
    echo "package-release: the archived sdtty runs in $TEST_IMAGE"
fi

ARCHIVE="$OUT/$name.tar.gz"
tar -C "$WORK" --sort=name --owner=0 --group=0 --numeric-owner \
    -czf "$ARCHIVE" "$name"
echo "package-release: wrote ${ARCHIVE#"$PROJECT_ROOT"/} ($(du -h "$ARCHIVE" | cut -f1))"
echo "$ARCHIVE"
