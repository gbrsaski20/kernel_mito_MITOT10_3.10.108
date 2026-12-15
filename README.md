# kernel_mito_MITOT10_3.10.108

> ## ⚠️ BUILDS, NEVER BOOTED ON HARDWARE
>
> `make zImage` succeeds with GCC 13.3.0 and produces a 3,498,712-byte image
> with the touch driver and MT8193 bridge linked in (see `BUILD-PROOF.txt`).
> It has **never been flashed to a Mito T10**. The only kernel proven to boot
> this tablet is the stock 3.4.67.
>
> Camera still has no driver. See [Blockers](#blockers).

Linux 3.10.108 kernel **overlay** for the Mito T10 (MediaTek MT6582,
1280x800 LVDS panel via MT8193 bridge, ARMv7 32-bit, Mali-400 MP2).

## What 3.10.108 does and does not change

3.10.108 (`NAME = END-OF-LIFE`, released 2017-11-04) is the final LTS point
release of the 3.10 series. Moving 3.10.57 -> 3.10.108 brings roughly 51
bug/security-fix releases. It does **not** by itself enable a newer Android.

For reference, the Lenovo A6000 that runs Android 10/11 uses a 3.10.108
kernel too — but the A6000 is a **Snapdragon 410 / MSM8916** device. Its
capability comes from the Qualcomm stack and community HAL work, not from the
kernel version number. Android compatibility here is governed by the vendor
blobs in `/system`, ramdisk/init/SELinux, and the display/touch/camera drivers.

## This is an overlay, not a kernel tree

It contains no `drivers/`, no `arch/arm/mm/`, no `Makefile`. It is copied on
top of a real tree by `setup-port.sh`:

```
kernel_mito_MITOT10_3.10.108/
├── setup-port.sh          installs this overlay into a base tree
├── patch-base.sh          runs all base-tree patches
├── patch-toolchain.sh     GCC >= 11 fixes
├── patch-gpio-atag.sh     GPIO-usage ATAG mechanism
├── mito_t10_defconfig     board defconfig
├── project/               board material (lcm, sound, vibrator, partition...)
├── multibridge/           MT8193 I2C bridge
├── *.h                    header shims the board code needs
├── PORTING.md             what differs from the 3.10.57 port
└── mk_bootimg.py          MTK boot.img wrapper
```

Base tree: `DeVviL/android_kernel_mediatek_giraffe`, branch `lineage-14.1`
(`VERSION 3 / PATCHLEVEL 10 / SUBLEVEL 108`). Chosen because it is MT6582,
3.10.108, and targets Android 7.1, matching the ViperOS 7.1.2 ROM already
ported for this board.

## Verified

| Item | Evidence |
|---|---|
| **Builds cleanly** | Fully verified: GCC 13.3.0, `make -j6 zImage` exits 0, 3,498,712-byte `zImage`. See `BUILD-PROOF.txt` |
| Banner reports 3.10.108 | `Linux version 3.10.108-xDev--g6e398bfb-dirty (gcc 13.3.0)` |
| **Touch driver built AND linked** | `tangleM32_16_driver.o` (122,920 B) produced; `tangleM32_16_read_byte` and `tpd_driver_init` present in `vmlinux`, `__initcall_tpd_driver_init6` in `.initcall6.init`, so the driver registers at boot |
| **MT8193 bridge built AND linked** | `mt8193_iic.o` (52,012 B); `mt8193_i2c_probe`, `mt8193_i2c_driver`, `__initcall_mt8193_mb_init6` in `vmlinux` |
| **Panel driver linked** | `mr906_hd_boe_lvds_mt8193_lcm_drv` at `0xc0a07a70` |
| zImage fits the 6 MiB boot partition | 3,498,712 B of 6,291,456 B (56%) |
| Partition table matches the real device | `PartInfo` patched to `android 0x3d80000`, `cache 0x7bd80000`, `usrdata 0x83d80000`, `fat 0x18bbdbc00` — cross-checked against `MT6582_Android_scatter.txt` **and** `/proc/dumchar_info` on a live device |
| Android 9 prerequisites in defconfig | `CONFIG_ANDROID_BINDER_IPC_32BIT=y`, `CONFIG_ASHMEM=y`, `CONFIG_SECURITY_SELINUX=y`, `CONFIG_LSM_MMAP_MIN_ADDR=32768`, `# CONFIG_SECURITY_SELINUX_POLICYDB_VERSION_MAX is not set` (so policy v30 is accepted) |
| Panel resolution and driver | `CONFIG_LCM_WIDTH=1280`, `CONFIG_LCM_HEIGHT=800`, `CONFIG_CUSTOM_KERNEL_LCM="mr906_hd_boe_lvds_mt8193"` |
| MT8193 bridge wired | `CONFIG_MTK_MULTIBRIDGE_SUPPORT=y`, `multibridge/mt8193/mt8193_iic.c` |

Note that the 3.10.57 port of this same board carries
`CONFIG_LCM_WIDTH=480` / `HEIGHT=854`, which is a different panel. 3.10.108
is the correct one here.

Also fixed in this overlay: the upstream board `PartInfo` was shifted by
`0x600000` from the real layout on almost every partition, which is what
caused a system image to be written to the wrong offset and a recovery image
to land in the kernel slot. See `project/common/partition_dumchar.h`.

## Blockers

### ~~1. No touchscreen driver is built~~ — FIXED, build-verified

The driver was never compiled: `tangleM32_16/` had no Makefile,
`mediatek/Makefile` had no `obj-y` guard for it, `drivers/input/touchscreen/Kconfig`
had no symbol to enable, and the shipped defconfig enabled EKTF2136 instead
(the wrong panel). `patch-touchpanel.sh` fixes all four, and it runs at the
end of `setup-port.sh` because it needs the board header that setup-port
installs.

Build-verified, not assumed:

```
drivers/input/touchscreen/mediatek/tangleM32_16/tangleM32_16_driver.o  122,920 B
arm-linux-gnueabi-nm vmlinux:
  c0760114 t tangleM32_16_read_byte
  c09bc8a8 t tpd_driver_init
  c09dd444 d __initcall_tpd_driver_init6     <- runs at boot, registers the driver
  c0b9bba8 b tpd_driver_list
```

The driver is in the image and its initcall is registered, so `tpd_driver_add()`
will populate `tpd_driver_list[]` at boot. What is **not** verified is whether
the panel then responds — that needs hardware (blocker 5).

### 2. No image sensor driver

`CONFIG_CUSTOM_KERNEL_IMGSENSOR=""`. Neither `gc2145_mipi_raw` nor
`gc0328_mipi_yuv` exists anywhere in the base tree or in the stock 3.4.67
reference. Camera cannot work until those drivers are written or ported.

### 3. Audio is a giraffe implementation, not the Mito one

The board's original code calls through a `loudspeaker_amp_operations` table
with AW8155 / PMIC hooks. The giraffe base calls plain `Speaker_Init()` /
`Sound_Speaker_*()`. The overlay uses the giraffe `yusu_android_speaker.{c,h}`
and does **not** build the AW8155 objects, so the external speaker amplifier
is unlikely to work.

### 4. EINT values come from fallbacks, not the bootloader

`project/compat.c` defines `cust_eint_touch_panel`, `cust_eint_als` and
friends as compile-time defaults. `patch-gpio-atag.sh` does port the
`ATAG_GPIO_USAGE_TAG` parser, so `gpio_usage->*` resolves — but the EINT
numbers themselves have not been checked against what this device's
bootloader actually sends. If the touch driver loads but never raises an
interrupt on hardware, look here.

### 5. Sensors disabled

Giraffe-only accelerometer / ALSPS / magnetometer drivers are off because
their board-specific `*_get_cust_*_hw` functions are absent.

### 6. Never booted

No hardware test at all. Panel, backlight, charging and suspend behaviour are
unknown. Always keep a stock `boot.img` backup.

## Building

```bash
git clone -b lineage-14.1 --depth 1 \
  https://github.com/DeVviL/android_kernel_mediatek_giraffe.git mt6582-3.10
cd mt6582-3.10
git tag baseline-pristine

sh /path/to/kernel_mito_MITOT10_3.10.108/setup-port.sh "$PWD"

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
make mito_t10_defconfig
make -j$(nproc) zImage

# wrap into an MTK boot.img
python3 /path/to/mk_bootimg.py \
  prebuilt/stock-boot.img arch/arm/boot/zImage boot-mito-3.10.108.img
```

CI runs the same steps in `.github/workflows/build-kernel-310108.yml` in the
original device repository.

### Toolchain notes

`patch-toolchain.sh` was validated with **GCC 13.3.0** and ships
`compiler-gcc13.h`. On GCC 12 you need an equivalent `compiler-gcc12.h`; it
is not provided.

32-bit host support is required to run the toolchain:

```bash
sudo apt install -y gcc-arm-linux-gnueabi
sudo dpkg --add-architecture i386 && sudo apt update
sudo apt install -y libc6:i386 libstdc++6:i386 zlib1g:i386
```

### What setup-port.sh overwrites

1. Requires `arch/arm/mach-mt6582/Makefile` to exist (fails fast otherwise)
2. `cp -a project/. arch/arm/mach-mt6582/mito_t10/` — **overwrites** existing
   content and does not clean first, so stale files from a previous run
   persist
3. `cp -a multibridge/. drivers/misc/mediatek/multibridge/` — same
4. Adds the multibridge `source` line to `drivers/misc/mediatek/Kconfig` and
   an `obj-y` line to `drivers/misc/mediatek/Makefile`, both guarded by
   `grep -q` so re-running is safe
5. Copies `mito_t10_defconfig`
6. Runs `patch-base.sh`

Commit a baseline before running it, and check afterwards that the inserted
Makefile line starts with a real TAB rather than a literal `t`. See
`PORTING.md` for what each patch changes.

### Compressed kernel for a 6 MiB boot partition

Boot and recovery are 6 MiB each. Configure XZ compression or the image will
not fit:

```
CONFIG_KERNEL_XZ=y
```

Typical result: ~3.4 MiB `zImage`, leaving ~2.6 MiB for the ramdisk.

## Prebuilt artifacts

`prebuilt/` is **not** included in this repository. The original device repo
carries:

```
prebuilt/stock-boot.img          stock MITO T10 boot image (donor)
prebuilt/zImage-3.10.108         built from this port, GCC 13.3.0
prebuilt/boot-mito-3.10.108.img  stock ramdisk + new 3.10.108 kernel
```

Build your own, or use the stock 3.4.67 kernel if you only need a kernel that
boots.

## Credits

Base kernel: `DeVviL/android_kernel_mediatek_giraffe` (`lineage-14.1`).
Earlier board port: `ferhung/kernel_mtk` `sprout/lp5.1` (3.10.57).
