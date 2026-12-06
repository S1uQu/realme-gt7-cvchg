#!/system/bin/sh
# =============================================================================
# gt7-preflight.sh — 在 realme GT7(RMX6688 / MT6993) 设备端「加载即验证」cvchg.ko
#
# 作用：确认针对 GT7 内核树编译出的 cvchg.ko 能 insmod，并读出：
#   - vermagic（模块与 uname -r 是否同树）
#   - 4 套 kprobe 钩子开关：full_hook / ladder_hook / warm_hook / pdo_hook
#   - 3 个统计节点：puc_stat / warm_stat / pdo_stat
#   - dmesg 中 cvchg 的注册日志
# 判定：puc_stat 第 3 字段 kprobe_ok == 1 → PASS。
# 全程默认关闭态，加载后立即 rmmod 还原，不写任何充电 votable / 温控节点。
#
# 入参（设备端运行，唯一参数为设备上的 ko 路径）：
#   sh gt7-preflight.sh [/data/local/tmp/cvchg.ko]
#
# 手动用法：
#   adb push 产物/cvchg/bin/cvchg.ko /data/local/tmp/cvchg.ko
#   adb push tools/gt7-preflight.sh    /data/local/tmp/gt7-preflight.sh
#   adb shell su -c 'sh /data/local/tmp/gt7-preflight.sh /data/local/tmp/cvchg.ko'
#
# 兼容 mksh / POSIX sh（不依赖 local、数组、bash 扩展）。
# =============================================================================
export PATH=/data/adb/ksu/bin:/data/adb/magisk:/sbin:/system/bin:/system/xbin:$PATH

KO="${1:-/data/local/tmp/cvchg.ko}"
P=/sys/module/cvchg/parameters
fail=0
loaded=0

# 任何退出路径都尝试还原（卸载），保证不留模块在内存
cleanup() {
    if [ "$loaded" = "1" ]; then
        echo "[*] rmmod cvchg ..."
        if rmmod cvchg 2>/dev/null; then
            echo "[+] 已卸载，全部还原"
        else
            echo "[!] rmmod 失败，请手动执行：su -c 'rmmod cvchg'"
        fi
    fi
}
trap 'cleanup' EXIT INT TERM HUP

echo "== gt7 preflight (cvchg vs realme GT7 / MT6993) =="

# --- 1. 前置：root 与 ko 存在 ---
[ "$(id -u 2>/dev/null)" = "0" ] || { echo "[X] 需要 root（请以 su -c 运行）"; exit 1; }
[ -f "$KO" ] || { echo "[X] 找不到 ko: $KO"; exit 1; }
kb=$(ls -l "$KO" 2>/dev/null | awk '{print $5}')
echo "[*] ko = $KO (${kb:-?} B)"

# --- 2. vermagic / modinfo（modinfo 缺失时退化读 .modinfo 字符串） ---
read_vermagic() {
    if command -v modinfo >/dev/null 2>&1; then
        modinfo "$KO" 2>/dev/null | awk -F': *' '/^vermagic:/{print $2; exit}'
        return
    fi
    if command -v strings >/dev/null 2>&1; then
        strings "$KO" 2>/dev/null | sed -n 's/^vermagic=//p' | head -n 1
        return
    fi
    grep -ao 'vermagic=[^ ]*' "$KO" 2>/dev/null | head -n 1 | sed 's/^vermagic=//'
}

if command -v modinfo >/dev/null 2>&1; then
    echo "-- modinfo --"
    modinfo "$KO" 2>/dev/null | grep -E '^(name|vermagic|description|srcversion|depends):' | sed 's/^/    /'
else
    echo "[i] 无 modinfo，改用字符串读取 .modinfo"
fi
vm_ko=$(read_vermagic)
vm_k=$(uname -r 2>/dev/null)
echo "[*] vermagic(ko) = ${vm_ko:-<读不到>}"
echo "[*] uname -r      = ${vm_k:-?}"
if [ -n "$vm_ko" ] && [ -n "$vm_k" ]; then
    case "$vm_ko" in
        "$vm_k"*) echo "[+] vermagic 前缀与 uname -r 一致" ;;
        *)        echo "[!] vermagic 与 uname -r 不一致（可能仍可加载，但 kprobe 锚点风险高）" ;;
    esac
fi

# --- 3. 若已加载先卸载 ---
if grep -q '^cvchg ' /proc/modules 2>/dev/null; then
    echo "[*] 检测到已加载 cvchg，先 rmmod"
    rmmod cvchg 2>/dev/null
    sleep 1
fi

# 清空 dmesg 缓冲，便于只看本次加载日志（受限则忽略）
dmesg -c >/dev/null 2>&1 || true

# --- 4. insmod ---
echo "[*] insmod $KO ..."
if ! insmod "$KO" 2>&1; then
    echo "[X] insmod 失败：常见原因 = vermagic 不匹配 / 符号 CRC 不符 / 内核版本不符 / 依赖模块缺失"
    echo "----- dmesg (tail 30) -----"
    dmesg 2>/dev/null | tail -n 30
    exit 1
fi
loaded=1
sleep 1
echo "[+] insmod OK"

# --- 5. 钩子开关与统计 ---
echo "== 钩子开关（$P）=="
[ -d "$P" ] || { echo "[X] 无 $P（模块未正确加载 sysfs 参数）"; fail=1; }
for f in full_hook ladder_hook warm_hook pdo_hook; do
    if [ -e "$P/$f" ]; then
        printf '    %-12s = %s\n' "$f" "$(cat "$P/$f" 2>/dev/null)"
    else
        printf '    %-12s = <缺失>\n' "$f"
        fail=1
    fi
done

echo "== 统计节点 =="
ps=$(cat "$P/puc_stat" 2>/dev/null)
ws=$(cat "$P/warm_stat" 2>/dev/null)
ds=$(cat "$P/pdo_stat" 2>/dev/null)
echo "  puc_stat  = ${ps:-<空>}   (calls patched kprobe_ok poisoned ladder_src desc_off skipped skip_reason)"
echo "  warm_stat = ${ws:-<空>}   (u_ok u_cap u_act u_orig p_ok p_cap p_act p_orig calls patched skipped)"
echo "  pdo_stat  = ${ds:-<空>}   (ok err_off ready_rn ready_imm online_off has_exit hits recovered skipped)"

# --- 6. dmesg 中 cvchg 日志 ---
echo "== dmesg (cvchg) =="
dmesg 2>/dev/null | grep -i cvchg | tail -n 30

# --- 7. 判定 puc_stat 第 3 字段 kprobe_ok ---
kp=$(printf '%s\n' "$ps" | awk '{print $3}')
warm_u_ok=$(printf '%s\n' "$ws" | awk '{print $1}')
warm_p_ok=$(printf '%s\n' "$ws" | awk '{print $5}')
pdo_ok=$(printf '%s\n' "$ds" | awk '{print $1}')
echo "== 结论 =="
case "$kp" in
    1) echo "  [OK] puc(ladder) kprobe 注册成功 (kprobe_ok=1) —— GT7 内核符号/锚点匹配" ;;
    *) echo "  [!!] puc 钩子未注册成功 (kprobe_ok=${kp:-空}) —— 结构偏移/锚点不同，需按 recon 反汇编调整"
       fail=1 ;;
esac
echo "  [info] warm u_ok=${warm_u_ok:-?} p_ok=${warm_p_ok:-?} ; pdo ok=${pdo_ok:-?}"
echo "  提示：钩子默认全 0，仅由 cvchg.sh 在 ENGAGE 接管期置 1；本 preflight 全程不写任何充电节点。"
echo "== preflight 结束（fail=$fail）=="
exit $fail
