#!/usr/bin/env bash
#
# audit-vold-deps.sh - resolve every shared library a binary needs and report
# the ones that are missing or only reachable through a path the linker
# namespace would block. Written for chasing "vold exits with status 1 and
# logs nothing" on an Android ROM port.
#
# usage:
#   ./audit-vold-deps.sh <root> [binary]
#
#   <root>    directory that CONTAINS system/ (an out/target/product/<dev>
#             tree, a mounted system image, or a mountpoint that has both
#             system/ and vendor/ next to each other)
#   [binary]  defaults to <root>/system/bin/vold
#
# examples:
#   ./audit-vold-deps.sh out/target/product/h872
#   ./audit-vold-deps.sh /mnt/rom                 # recovery: mount system,vendor,product,odm under /mnt/rom
#   ./audit-vold-deps.sh /mnt/rom /mnt/rom/system/bin/vold
#
# exit: 0 = every dependency resolved, 1 = something is missing, 2 = bad input

set -u

ROOT=${1:-}
[ -n "$ROOT" ] || { echo "usage: $0 <root-containing-system/> [binary]" >&2; exit 2; }
[ -d "$ROOT" ] || { echo "not a directory: $ROOT" >&2; exit 2; }

BIN=${2:-$ROOT/system/bin/vold}
[ -f "$BIN" ] || { echo "binary not found: $BIN" >&2; exit 2; }
command -v readelf >/dev/null || { echo "readelf not found (install binutils)" >&2; exit 2; }

# --- where the loader is allowed to look -------------------------------------
# Keep this list ordered the way bionic would search, and keep vndk/apex paths
# separate: a hit there means "present, but the namespace config has to permit
# /apex or /system/lib64/vndk-*".
SYSDIRS=()
for d in "$ROOT/system/lib64" "$ROOT/system/lib" \
         "$ROOT/system_ext/lib64" "$ROOT/product/lib64" \
         "$ROOT/system_ext/lib" "$ROOT/product/lib"; do
    [ -d "$d" ] && SYSDIRS+=("$d")
done

VENDORDIRS=()
for d in "$ROOT/vendor/lib64" "$ROOT/odm/lib64" "$ROOT/vendor/lib" "$ROOT/odm/lib"; do
    [ -d "$d" ] && VENDORDIRS+=("$d")
done

APEXDIRS=()
for d in "$ROOT"/apex/*/lib64 "$ROOT"/system/lib64/vndk-* "$ROOT"/system/lib64/vndk-sp-*; do
    [ -d "$d" ] && APEXDIRS+=("$d")
done

needed() {  # needed <file> -> prints DT_NEEDED entries, one per line
    readelf -d "$1" 2>/dev/null \
        | sed -n 's/.*(NEEDED).*Shared library: \[\(.*\)\]/\1/p'
}

find_lib() {  # find_lib <soname> -> echoes "path<TAB>class" or nothing
    local name=$1 d
    for d in "${SYSDIRS[@]}";   do [ -e "$d/$name" ] && { printf '%s\tSystem\n' "$d/$name"; return; }; done
    for d in "${VENDORDIRS[@]}"; do [ -e "$d/$name" ] && { printf '%s\tVendor\n' "$d/$name"; return; }; done
    for d in "${APEXDIRS[@]}";   do [ -e "$d/$name" ] && { printf '%s\tApex/VNDK\n' "$d/$name"; return; }; done
}

echo "root      : $ROOT"
echo "binary    : $BIN"
echo "search    : ${SYSDIRS[*]:-none} ${VENDORDIRS[*]:-} (${#APEXDIRS[@]} apex/vndk dirs)"
echo

declare -A SEEN=()
MISSING=()
RISKY=()
QUEUE=("$BIN")

while [ ${#QUEUE[@]} -gt 0 ]; do
    cur=${QUEUE[0]}; QUEUE=("${QUEUE[@]:1}")
    for dep in $(needed "$cur"); do
        # the ELF interpreter itself is never in a lib dir; not a real dep
        case $dep in ld-linux*|linker|linker64|ld-android.so) continue ;; esac
        [ -n "${SEEN[$dep]:-}" ] && continue
        SEEN[$dep]=1
        hit=$(find_lib "$dep")
        if [ -z "$hit" ]; then
            MISSING+=("$dep  (needed by $(basename "$cur"))")
            printf 'MISSING   %-28s needed by %s\n' "$dep" "$(basename "$cur")"
            continue
        fi
        path=${hit%%$'\t'*}; cls=${hit##*$'\t'}
        real=$(readlink -f "$path" 2>/dev/null || echo "$path")
        if [ "$cls" = "Apex/VNDK" ]; then
            RISKY+=("$dep -> $real  (namespace must permit /apex or vndk)")
            printf 'APEX/VNDK %-28s -> %s\n' "$dep" "$real"
        else
            printf 'ok        %-28s -> %s\n' "$dep" "$real"
        fi
        QUEUE+=("$path")
    done
done

echo
if [ ${#MISSING[@]} -gt 0 ]; then
    echo "RESULT: ${#MISSING[@]} missing library(ies) - this alone kills the process"
    echo "        at exec time with a silent exit, exactly like the log shows:"
    for m in "${MISSING[@]}"; do echo "        - $m"; done
    echo
    echo "        fix: add the owning module to PRODUCT_PACKAGES in"
    echo "             device/lge/msm8996-common/msm8996.mk (or fix the module"
    echo "             that should have pulled it in), then rebuild the image."
    exit 1
fi

echo "RESULT: all DT_NEEDED entries resolved."
[ ${#RISKY[@]} -gt 0 ] && {
    echo "        but note the libs above that live under /apex or vndk-*:"
    echo "        a hand-written ld.config.txt that lacks those paths makes the"
    echo "        loader reject them ('not accessible for the namespace')."
}
exit 0
