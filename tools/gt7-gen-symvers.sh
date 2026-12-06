#!/usr/bin/env bash
# =============================================================================
# gt7-gen-symvers.sh — 针对 realme GT7 内核树重建 src/cvchg.symvers
#
# 背景：cvchg.ko 以 KBUILD_EXTRA_SYMBOLS 引用 src/cvchg.symvers 里的少量导出符号 CRC
#       （原一加13 版为 alt_cb_patch_nops / memset）。换内核树后这些 CRC 必须与 GT7 内核一致，
#       否则 insmod 报 "disagrees about version of symbol" / CRC 不符。
#
# 用法（在 Linux 构建机、已取得 GT7 内核源码树并跑过一次编译生成 Module.symvers）：
#   KT=/path/to/android_kernel_common_realme_mt6993  ./tools/gt7-gen-symvers.sh
#
# 说明：优先从 $KT/Module.symvers 抓取；若某符号在 vmlinux 中导出，一定能在其中找到。
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
: "${KT:?请设置 KT 指向 GT7 内核树（含 Module.symvers）}"
[ -f "$KT/Module.symvers" ] || { echo "错误：$KT/Module.symvers 不存在，请先在该内核树完成一次编译" >&2; exit 1; }

OUT="$REPO/src/cvchg.symvers"
TMP="$(mktemp)"
# 需要保留的导出符号（与原版一致；如构建后 llvm-nm -u 出现其它 undefined 再加）
SYMS="alt_cb_patch_nops memset"

echo "== 从 $KT/Module.symvers 提取导出符号 CRC =="
: > "$TMP"
for s in $SYMS; do
    # Module.symvers 格式: CRC<TAB>Symbol<TAB>Module<TAB>ExportType...
    line=$(awk -F'\t' -v s="$s" '$2==s {print; exit}' "$KT/Module.symvers")
    if [ -z "$line" ]; then
        echo "  [WARN] 未在 Module.symvers 找到 $s（可能在 vmlinux 主干、或名称不同）" >&2
    else
        echo "  $s -> $(echo "$line" | cut -f1)"
        printf '%s\n' "$line" >> "$TMP"
    fi
done
if [ ! -s "$TMP" ]; then echo "错误：未提取到任何符号，检查符号名是否随内核变化" >&2; rm -f "$TMP"; exit 1; fi
mv "$TMP" "$OUT"
echo "== 写入 $OUT =="
cat "$OUT"

echo
echo "下一步：DEVICE=gt7 KT=$KT ./src/build.sh --all --pack"
echo "构建后用  llvm-nm -u 产物/cvchg.ko  核对所有 undefined 符号都在 $KT/Module.symvers 或本文件里。"
