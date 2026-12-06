#!/system/bin/env bash
# 在 Linux VM 内编译 cvchg 外部模块（arm64），使用已准备内核树 + 设备精确 CRC 的 Module.symvers。
# 用法： bash build-cvchg-in-vm.sh [TREE] [SYMVERS]
set -euo pipefail
TREE="${1:-/home/wekit/ack}"
SYM="${2:-/home/wekit/device-Module.symvers}"
BUILD="${BUILD:-/home/wekit/cvchg-build}"
NDK=/home/wekit/android-sdk/ndk/30.0.14904198/toolchains/llvm/prebuilt/linux-x86_64/bin
export PATH="$NDK:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

echo "[*] TREE=$TREE"
echo "[*] kernel.release=$(cat "$TREE/include/config/kernel.release" 2>/dev/null)"
echo "[*] SYMVERS=$SYM ($(wc -l < "$SYM" 2>/dev/null) lines)"
echo "[*] BUILD=$BUILD"

make -C "$TREE" M="$BUILD" ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- \
     KBUILD_EXTRA_SYMBOLS="$SYM" modules

KO="$BUILD/cvchg.ko"
[ -f "$KO" ] || { echo "[X] no ko"; exit 1; }
echo "=== undefined symbols ==="
"$NDK/llvm-nm" -u "$KO" || true
echo "=== vermagic ==="
"$NDK/llvm-objdump" -s -j .modinfo "$KO" 2>/dev/null | tr -d '\000' | grep -o 'vermagic=[^ ]*' || true
echo "=== __versions (crc) count ==="
"$NDK/llvm-readelf" -S "$KO" 2>/dev/null | grep -i versions || true
echo "[OK] $KO ($(stat -c%s "$KO") B)"
