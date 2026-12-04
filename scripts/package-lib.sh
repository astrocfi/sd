# shellcheck shell=bash
#
# Helpers shared by the package scripts, scripts/package-linux.sh and
# scripts/package-mac.sh. Source this file; do not run it.
#
# A package script sets PACKAGE_NAME (for messages) and MAKEFILE, defines
# platform_option for its own options, and then calls, in order:
#
#   package_parse_args "$@"    the options every package script takes
#   package_prepare            check them, and copy src/ to the work directory
#   package_build [ARGS...]    make sdtty and sd_calls.dat there
#   (its own checks of $WORK/src/sdtty)
#   package_version            read Sdtty's version, and check it against --tag
#   package_stage PLATFORM     stage sd-<version>-<PLATFORM>/ with a README.txt
#   package_run_archived ...   run Sdtty from a copy of the staged directory
#   package_archive            write the .tar.gz and print its path
#
# The README.txt begins with what the script's package_readme_platform prints,
# and has what its package_readme_extra prints, if it defines that, after the
# instructions for starting Sdtty.

# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_checks_conf

MANUALS="$BUILD_ROOT/docs/output"
TAG=""
OUT="$BUILD_ROOT/release"

package_fail() {
    echo "$PACKAGE_NAME: FAILED -- $*" >&2
    exit 1
}

package_say() {
    echo "$PACKAGE_NAME: $*"
}

# The help: the script's leading comment, from its third line to the first
# line that isn't a comment.
package_usage() {
    sed -n '3,/^$/p' "$0" | sed 's/^# \{0,1\}//'
}

# package_parse_args ARGS...
# Read --manuals, --tag, --out, and --help. Any other option goes to the
# script's platform_option, which returns 1 for an option it doesn't know,
# and otherwise sets PACKAGE_SHIFT to the number of arguments it used.
package_parse_args() {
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
            -h | --help)
                package_usage
                exit 0
                ;;
            *)
                PACKAGE_SHIFT=0
                if ! platform_option "$@"; then
                    echo "error: unknown option $1" >&2
                    package_usage >&2
                    exit 2
                fi
                shift "$PACKAGE_SHIFT"
                ;;
        esac
    done
}

# package_prepare
# Check the common options, and copy the tracked sources to $WORK/src, so that
# a build already in src/ (perhaps with another makefile) neither affects this
# one nor is disturbed by it.
package_prepare() {
    [[ -z "$TAG" || "$TAG" =~ ^v[0-9]+\.[0-9]+$ ]] ||
        package_fail "the tag must look like v39.87, not '$TAG'"
    [[ -d "$MANUALS" ]] ||
        package_fail "no manuals in $MANUALS; run scripts/build-docs.sh first, or give --manuals"
    require_tool make "Install make and a C++ compiler." || exit 1

    ensure_build_dir "$OUT"
    OUT="$(cd "$OUT" && pwd)"
    WORK="$OUT/work"
    rm -rf "$WORK"
    mkdir -p "$WORK/src"
    local f src_files
    mapfile -t src_files < <(list_files 'src/*')
    for f in "${src_files[@]}"; do
        cp "$PROJECT_ROOT/$f" "$WORK/src/"
    done
}

# package_build [MAKE_ARGS...]
# Build sdtty and sd_calls.dat in $WORK/src with $MAKEFILE, passing make any
# extra arguments (variable settings, say).
package_build() {
    local jobs
    jobs=$(getconf _NPROCESSORS_ONLN 2> /dev/null || echo 2)
    package_say "building Sdtty with $MAKEFILE"
    if ! (cd "$WORK/src" &&
        make -j "$jobs" -f "$MAKEFILE" "$@" sdtty sd_calls.dat > ../build.log 2>&1); then
        tail -40 "$WORK/build.log" >&2
        package_fail "make stopped with an error; the end of its output is above"
    fi
}

# package_version
# Set SD_VERSION to the version Sdtty reports, and VERSION to the one the
# archive is named for: the tag's, which must match, or else Sdtty's and the
# commit (39.87-1a2b3c4).
package_version() {
    # Sdtty's first line of -help is "Sd version 39.87 : ui1.13tty".
    SD_VERSION=$("$WORK/src/sdtty" -help 2>&1 | head -1 |
        awk '$1 == "Sd" && $2 == "version" { print $3 }')
    [[ -n "$SD_VERSION" ]] || package_fail "could not read the version from sdtty -help"
    if [[ -n "$TAG" ]]; then
        [[ "${TAG#v}" == "$SD_VERSION" ]] ||
            package_fail "the tag is $TAG, but Sdtty reports version $SD_VERSION; update the version in the source, or tag the right commit"
        VERSION="$SD_VERSION"
    else
        VERSION="$SD_VERSION-$(git -C "$PROJECT_ROOT" rev-parse --short=7 HEAD)"
    fi
}

# package_stage PLATFORM
# Stage sdtty, sd_calls.dat, the manuals, README.md, LICENSE, and a README.txt
# in $WORK/sd-<version>-<PLATFORM>, and set NAME and STAGE.
package_stage() {
    NAME="sd-$VERSION-$1"
    STAGE="$WORK/$NAME"
    mkdir -p "$STAGE/doc"
    cp "$WORK/src/sdtty" "$WORK/src/sd_calls.dat" "$STAGE/"
    cp "$PROJECT_ROOT/LICENSE" "$PROJECT_ROOT/README.md" "$STAGE/"
    # The manuals in every format but PostScript, which the PDF replaces.
    find "$MANUALS" -maxdepth 1 -type f ! -name '*.ps' -exec cp {} "$STAGE/doc/" \;
    [[ -f "$STAGE/doc/sd_doc.html" ]] ||
        package_fail "$MANUALS has no sd_doc.html; build all the manuals first"

    {
        package_readme_platform
        cat << EOF

To start it, run it from this directory, giving the level:

    cd $NAME
    ./sdtty c4

Sdtty reads its call database, sd_calls.dat, from the current directory. To
run it from elsewhere, give the database's path:

    /path/to/$NAME/sdtty -db /path/to/$NAME/sd_calls.dat c4
EOF
        if declare -F package_readme_extra > /dev/null; then
            echo
            package_readme_extra
        fi
        cat << EOF

The manuals are in doc/: start with sd_doc.html (also as sd_doc.pdf and
sd_doc.txt). Release notes are in relnotes.html.

Sd is free software under the GNU General Public License, version 2 or later;
see LICENSE. The source is at https://github.com/astrocfi/sd, and each release
there includes the source it was built from.
EOF
    } > "$STAGE/README.txt"

    # Where package_run_archived runs it, known in advance so that a command
    # given to package_run_archived can name it (to mount it in a container).
    RUN_DIR="$WORK/run/$NAME"
}

# package_run_archived [COMMAND...]
# Run Sdtty as a caller would: from a fresh copy of the staged directory
# ($RUN_DIR), without -db, so that it must find sd_calls.dat beside it. Each
# run gets a fresh copy, since Sdtty writes its sequence file there. COMMAND,
# if given, runs it (docker run ..., or arch -x86_64). Fails, showing the
# output, unless Sdtty starts a sequence.
package_run_archived() {
    local transcript
    rm -rf "$WORK/run"
    mkdir -p "$WORK/run"
    cp -R "$STAGE" "$WORK/run/"
    transcript=$(cd "$RUN_DIR" && printf 'heads start\nquit\ny\n' |
        "$@" ./sdtty c4 -diagnostic -no_console -no_graphics -no_color 2>&1) || true
    if ! grep -q '^HEADS' <<< "$transcript"; then
        printf '%s\n' "$transcript" >&2
        return 1
    fi
}

# package_archive
# Write $OUT/<name>.tar.gz, with the files in name order and owned by root, so
# that the archive doesn't depend on who built it. Prints its path last.
package_archive() {
    local archive="$OUT/$NAME.tar.gz" owner_args
    if tar --version 2> /dev/null | grep -q 'GNU tar'; then
        owner_args=(--owner=0 --group=0 --numeric-owner)
    else
        # The BSD tar of macOS.
        owner_args=(--uid 0 --gid 0 --numeric-owner)
    fi
    (cd "$WORK" && find "$NAME" -print | LC_ALL=C sort > files.txt)
    # COPYFILE_DISABLE keeps macOS's tar from adding ._ files for extended
    # attributes.
    (cd "$WORK" && COPYFILE_DISABLE=1 tar "${owner_args[@]}" --no-recursion \
        -czf "$archive" -T files.txt)
    package_say "wrote ${archive#"$PROJECT_ROOT"/} ($(du -h "$archive" | cut -f1))"
    echo "$archive"
}
