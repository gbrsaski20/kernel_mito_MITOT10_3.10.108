#!/bin/sh
# Make the tangleM32_16 touchscreen driver actually build on the giraffe
# 3.10.108 base tree.
#
# Run from the ROOT of an installed mt6582-3.10 tree, AFTER setup-port.sh:
#
#   sh /path/to/patch-touchpanel.sh
#
# Runs after setup-port.sh because it needs arch/arm/mach-mt6582/mito_t10/
# to exist (that is where tpd_custom_tangleM32_16.h lands).
#
# Idempotent: safe to re-run.
set -e

PORT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
TPD_DIR=drivers/input/touchscreen/mediatek
DRV_DIR=$TPD_DIR/tangleM32_16

[ -f arch/arm/mach-mt6582/Makefile ] || {
    echo "not a MT6582 3.10 tree (run setup-port.sh first)" >&2
    exit 1
}
[ -f "$DRV_DIR/tangleM32_16_driver.c" ] || {
    echo "missing $DRV_DIR/tangleM32_16_driver.c" >&2
    exit 1
}
[ -f arch/arm/mach-mt6582/mito_t10/touchpanel/tangleM32_16/tpd_custom_tangleM32_16.h ] || {
    echo "missing board header; setup-port.sh did not install project/touchpanel/" >&2
    exit 1
}

# ---------------------------------------------------------------------------
# 1. The driver directory has no Makefile at all, so kbuild never descends
#    into it. GT9XX/Makefile shows the expected pattern: it adds both the
#    board custom-header directory and the driver directory to the include
#    path, then lists its objects.
# ---------------------------------------------------------------------------
if [ ! -f "$DRV_DIR/Makefile" ]; then
    cat > "$DRV_DIR/Makefile" <<'EOF'
include $(srctree)/drivers/misc/mediatek/Makefile.custom

# Board-specific header: tpd_custom_tangleM32_16.h is installed by
# setup-port.sh into the machine directory, not into the driver directory.
ccflags-y += -I$(srctree)/arch/arm/mach-$(MTK_PLATFORM)/$(ARCH_MTK_PROJECT)/touchpanel/tangleM32_16/
ccflags-y += -I$(srctree)/drivers/input/touchscreen/mediatek/tangleM32_16/
ccflags-y += -I$(srctree)/drivers/input/touchscreen/mediatek/

obj-y	+=  tangleM32_16_driver.o
EOF
    echo "created $DRV_DIR/Makefile"
else
    echo "$DRV_DIR/Makefile already present, leaving it alone"
fi

# ---------------------------------------------------------------------------
# 2. Nothing in mediatek/Makefile references tangleM32_16, so even with a
#    Makefile in place kbuild never enters the directory. Append a guard in
#    the same style as the other 48 drivers there.
# ---------------------------------------------------------------------------
if ! grep -q 'tangleM32_16/' "$TPD_DIR/Makefile"; then
    cat >> "$TPD_DIR/Makefile" <<'EOF'

ifeq ($(CONFIG_TOUCHSCREEN_MTK_TANGLEM32_16),y)
obj-y	+=  tangleM32_16/
endif
EOF
    echo "appended tangleM32_16 guard to $TPD_DIR/Makefile"
else
    echo "$TPD_DIR/Makefile already references tangleM32_16"
fi

# ---------------------------------------------------------------------------
# 3. The Kconfig has no symbol for this driver, so the guard in step 2 could
#    never be satisfied. Add it next to the other MediaTek panel options.
# ---------------------------------------------------------------------------
KC=drivers/input/touchscreen/Kconfig
if ! grep -q 'TOUCHSCREEN_MTK_TANGLEM32_16' "$KC"; then
    python3 - "$KC" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()

anchor = 'config TOUCHSCREEN_MTK_EKTF2136'
assert anchor in s, 'Kconfig anchor missing'

entry = '''config TOUCHSCREEN_MTK_TANGLEM32_16
\tbool "Tangle M32-16 for Mediatek package"
\tdepends on TOUCHSCREEN_MTK
\thelp
\t  Tangle M32-16 capacitive touch panel, used on the MITO T10 tablet.

'''
s = s.replace(anchor, entry + anchor, 1)
open(p, 'w').write(s)
print('added TOUCHSCREEN_MTK_TANGLEM32_16 to Kconfig')
PY
else
    echo "$KC already has TOUCHSCREEN_MTK_TANGLEM32_16"
fi

# ---------------------------------------------------------------------------
# 4. Enable it in the defconfig. Also drop EKTF2136, which is enabled in the
#    shipped defconfig but is not the panel this tablet has - leaving both on
#    compiles an unused driver and registers a second touch device.
# ---------------------------------------------------------------------------
DC=arch/arm/configs/mito_t10_defconfig
if ! grep -q '^CONFIG_TOUCHSCREEN_MTK_TANGLEM32_16=y' "$DC"; then
    python3 - "$DC" <<'PY'
import sys
p = sys.argv[1]
lines = open(p).read().splitlines()
out = []
inserted = False
for l in lines:
    if l.startswith('CONFIG_TOUCHSCREEN_MTK_EKTF2136='):
        # replace the wrong driver with the right one
        if not inserted:
            out.append('CONFIG_TOUCHSCREEN_MTK_TANGLEM32_16=y')
            inserted = True
        out.append('# CONFIG_TOUCHSCREEN_MTK_EKTF2136 is not set')
        continue
    out.append(l)
if not inserted:
    out.append('CONFIG_TOUCHSCREEN_MTK_TANGLEM32_16=y')
open(p, 'w').write('\n'.join(out) + '\n')
print('defconfig updated')
PY
else
    echo "defconfig already enables TOUCHSCREEN_MTK_TANGLEM32_16"
fi

echo
echo "touchpanel patch applied. Verify with:"
echo "  grep -n tangleM32_16 $TPD_DIR/Makefile $TPD_DIR/tangleM32_16/Makefile"
echo "  grep -n TANGLEM32_16 $KC $DC"
echo "  make mito_t10_defconfig && grep TANGLE arch/arm/configs/.config"
