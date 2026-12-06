#!/usr/bin/env bash
# =============================================================================
# build-gt7.sh — GT7 一键构建/打包封装（在 Linux 构建机上运行）
#
#   KT=/path/to/android_kernel_common_realme_mt6993  ./tools/build-gt7.sh
#   KT=...  ./tools/build-gt7.sh --symvers     # 先按 GT7 内核重建 cvchg.symvers 再构建打包
#
# 依赖：clang / ld.lld(LLVM)、pyelftools 的 python3、zip、mksh(或 sh -n 回退)、node(可选)。
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
: "${KT:?请设置 KT 指向 GT7 内核树（含 Module.symvers，且 scripts/mod/modpost 已编译）}"

if [ "${1:-}" = "--symvers" ]; then
    KT="$KT" "$HERE/gt7-gen-symvers.sh"
fi

cd "$REPO"
DEVICE=gt7 KT="$KT" ./src/build.sh --all --pack
echo
echo "== 完成 =="
ls -l 产物/cvchg.ko 产物/cvchg/bin/cvchg.ko 产物/cvchg-*.zip 2>/dev/null || true
