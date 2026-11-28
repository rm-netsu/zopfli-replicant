#!/usr/bin/env bash
# Build the official Zopfli reference CLIs used by the zopfli-replicant
# differential suites:
#
#   zopfli-<version>  the official CLI of every release 1.0.0-1.0.3,
#                     built from the official tagged sources
#
# 1.0.3 is built from the vendored untouched upstream distribution
# (vendor/zopfli-zopfli-1.0.3/, kept as the independent reference and
# audit baseline); 1.0.0-1.0.2 are downloaded on demand from the official
# tags and verified against binaries/SHA256SUMS. Building each release
# from its real tagged sources is what makes the CLI genuinely reproduce
# that release's bitstream behavior.
#
# Output directory: $OUT_DIR (default: this script's directory, i.e. the
# package's binaries/). Vendor trees: $VENDOR_DIR (default: $OUT_DIR/vendor).
# The enclosing zlib-fingerprint repository calls this script with both
# pointing at its own binaries/ directory.
set -e

PDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="${OUT_DIR:-$PDIR}"
VENDOR_DIR="${VENDOR_DIR:-$OUT_DIR/vendor}"
SUMS="$PDIR/SHA256SUMS"
mkdir -p "$VENDOR_DIR"

if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" ]]; then
    EXT=".exe"
else
    EXT=""
fi

check_binary() {
    local name="$1"
    local bin_file="$OUT_DIR/$name$EXT"
    if [ -f "$bin_file" ]; then
        echo "-> [SKIP] $bin_file already exists."
        return 0
    fi
    return 1
}

fetch() { # fetch <url> <dest-file> (atomic: partial downloads never persist)
    if [ -f "$2" ]; then
        return 0
    fi
    echo "   downloading $(basename "$2")..."
    curl -fsSL --retry 2 --max-time 180 -o "$2.part" "$1" && mv "$2.part" "$2" || {
        rm -f "$2.part" "$2"
        return 1
    }
}

build_zopfli() { # build_zopfli <version>
    local ver="$1"
    if check_binary "zopfli-$ver"; then return 0; fi
    echo "[zopfli] Building zopfli $ver..."
    local tag="zopfli-$ver"
    local dir="$VENDOR_DIR/zopfli-zopfli-$ver"
    if [ ! -d "$dir" ] && [ -d "$PDIR/vendor/zopfli-zopfli-$ver" ]; then
        # The committed vendored reference tree (always the case for 1.0.3
        # when this script is delegated to by the enclosing repository).
        dir="$PDIR/vendor/zopfli-zopfli-$ver"
    elif [ ! -d "$dir" ]; then
        fetch "https://codeload.github.com/google/zopfli/tar.gz/refs/tags/$tag" "$VENDOR_DIR/$tag.tar.gz"
        # Verify against the recorded official tarball checksums.
        local expected actual
        expected=$(awk -v t="$tag.tar.gz" '$2 == t {print $1}' "$SUMS")
        actual=$(sha256sum "$VENDOR_DIR/$tag.tar.gz" | awk '{print $1}')
        if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
            echo "sha256 mismatch for $tag.tar.gz (expected $expected, got $actual)" >&2
            rm -f "$VENDOR_DIR/$tag.tar.gz"
            exit 1
        fi
        tar -xzf "$VENDOR_DIR/$tag.tar.gz" -C "$VENDOR_DIR"
    fi
    # 1.0.0/1.0.1 ship a lowercase makefile whose default target builds
    # ./zopfli directly; 1.0.2+ have a Makefile with a zopfli target.
    local target="zopfli"
    if [ ! -f "$dir/Makefile" ]; then
        target=""
    fi
    ( cd "$dir" && make $target )
    cp "$dir/zopfli$EXT" "$OUT_DIR/zopfli-$ver$EXT"
    echo "-> built zopfli-$ver$EXT"
}

for ver in 1.0.0 1.0.1 1.0.2 1.0.3; do
    build_zopfli "$ver"
done
