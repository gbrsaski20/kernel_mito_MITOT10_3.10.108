#!/bin/sh
# Install the MITO T10 port into a fresh Linux 3.10.108 MT6582 tree.
#
# Usage:
#   sh /path/to/kernel-3.10.108/setup-port.sh /path/to/mt6582-3.10
#
# Base tree: https://github.com/DeVviL/android_kernel_mediatek_giraffe  branch lineage-14.1
set -e

PORT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
TREE=${1:-.}
cd "$TREE"

[ -f arch/arm/mach-mt6582/Makefile ] || { echo "not a MT6582 3.10 tree: $TREE" >&2; exit 1; }

# Board directory. The base tree's mach-mt6582/Makefile pulls it in via
# ARCH_MTK_PROJECT, which mito_t10_defconfig sets to mito_t10.
#
# Start from a clean slate: cp -a does not delete, so files left behind by an
# earlier run would survive and be compiled. Removing the directory means the
# result depends only on this overlay.
if [ -d arch/arm/mach-mt6582/mito_t10 ]; then
    echo "removing stale arch/arm/mach-mt6582/mito_t10"
    rm -rf arch/arm/mach-mt6582/mito_t10
fi
mkdir -p arch/arm/mach-mt6582/mito_t10
cp -a "$PORT"/project/. arch/arm/mach-mt6582/mito_t10/

# MT8193 LVDS bridge driver.
if [ -d drivers/misc/mediatek/multibridge ]; then
    echo "removing stale drivers/misc/mediatek/multibridge"
    rm -rf drivers/misc/mediatek/multibridge
fi
mkdir -p drivers/misc/mediatek/multibridge
cp -a "$PORT"/multibridge/. drivers/misc/mediatek/multibridge/

# Wire it into the mediatek driver menu / build.
grep -q 'multibridge/Kconfig' drivers/misc/mediatek/Kconfig || \
  sed -i '/source "drivers\/misc\/mediatek\/Kconfig.drivers"/a source "drivers/misc/mediatek/multibridge/Kconfig"' \
    drivers/misc/mediatek/Kconfig
# Use printf to build the line: some sed builds (notably BusyBox) emit a
# literal 't' for \t, which turns this into a Makefile syntax error.
#
# The trailing slash is mandatory. Without it kbuild does not treat the entry
# as a directory and hands the raw path to the linker, which fails with
#   arm-linux-gnueabi-ld: cannot find .../multibridge: file format not recognized
if ! grep -q 'obj-.*multibridge/' drivers/misc/mediatek/Makefile; then
    printf 'obj-$(CONFIG_MTK_MULTIBRIDGE_SUPPORT)\t+= multibridge/\n' > /tmp/.mb_line
    sed -i '/^obj-\$(CONFIG_MTK_VIDEO) += video\/$/r /tmp/.mb_line' \
        drivers/misc/mediatek/Makefile
    rm -f /tmp/.mb_line
fi

# Defconfig.
cp "$PORT/mito_t10_defconfig" arch/arm/configs/mito_t10_defconfig

# All base-tree patches (toolchain, GPIO ATAG, headers, sensor defines).
sh "$PORT/patch-base.sh"

# Touch panel driver. Needs the board directory from above, so it runs last.
sh "$PORT/patch-touchpanel.sh"

# ---------------------------------------------------------------------------
# Verify the two build-graph edits actually landed in a usable form. Both have
# silently broken the build before, so check instead of assuming.
# ---------------------------------------------------------------------------
MB_LINE=$(grep 'multibridge' drivers/misc/mediatek/Makefile)
case "$MB_LINE" in
    *'multibridge/') ;;
    *)
        echo "ERROR: multibridge obj line lacks a trailing slash:" >&2
        echo "  $MB_LINE" >&2
        exit 1
        ;;
esac
case "$MB_LINE" in
    *'obj-$(CONFIG_MTK_MULTIBRIDGE_SUPPORT)	'*) ;;
    *)
        echo "ERROR: multibridge obj line does not start with a TAB:" >&2
        echo "  $MB_LINE" >&2
        exit 1
        ;;
esac

grep -q 'obj-.*tangleM32_16/' drivers/input/touchscreen/mediatek/Makefile || {
    echo "ERROR: tangleM32_16 guard missing from touchscreen Makefile" >&2
    exit 1
}
grep -q 'CONFIG_TOUCHSCREEN_MTK_TANGLEM32_16=y' arch/arm/configs/mito_t10_defconfig || {
    echo "ERROR: defconfig does not enable the tangleM32_16 driver" >&2
    exit 1
}

echo "MITO T10 port installed into $TREE"
