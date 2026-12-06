#!/system/bin/sh
# =============================================================================
# gt7-recon.sh — realme GT7 充电栈实机探测（只读，不写任何节点）  v2
# 修正：避免使用函数名 r（mksh 中 r=fc -e - 别名会报 history functions not available）。
# =============================================================================
export PATH=/sbin:/system/sbin:/system/bin:/system/xbin:$PATH
sec() { echo; echo "===== $* ====="; }
kv()  { printf '  %-26s = %s\n' "$1" "$2"; }
py()  { if [ -e "$1" ]; then cat "$1" 2>/dev/null; fi; }

echo "############################################################"
echo "# cvchg GT7 recon v2  $(date 2>/dev/null)"
echo "############################################################"

sec "DEVICE / BUILD"
kv "ro.product.model"      "$(getprop ro.product.model)"
kv "ro.product.device"     "$(getprop ro.product.device)"
kv "ro.product.name"       "$(getprop ro.product.name)"
kv "ro.product.brand"      "$(getprop ro.product.brand)"
kv "ro.board.platform"     "$(getprop ro.board.platform)"
kv "ro.hardware"           "$(getprop ro.hardware)"
kv "android.release"       "$(getprop ro.build.version.release)"
kv "android.sdk"           "$(getprop ro.build.version.sdk)"
kv "build.display.id"      "$(getprop ro.build.display.id)"
kv "build.fingerprint"     "$(getprop ro.build.fingerprint)"
kv "oplusrom"              "$(getprop ro.build.version.oplusrom)"
kv "oplus.version"         "$(getprop ro.oplus.version)"
kv "realmeui.version"      "$(getprop ro.realmeui.version)"
kv "selinux(getenforce)"   "$(getenforce 2>/dev/null)"

sec "KERNEL"
kv "uname -a"   "$(uname -a 2>/dev/null)"
kv "/proc/version" "$(py /proc/version)"

sec "ROOT / MANAGER"
kv "id"         "$(id 2>/dev/null)"
kv "magisk"     "$(magisk -v 2>/dev/null)"
kv "ksud"       "$(ksud -V 2>/dev/null)"
kv "modules"    "$(ls /data/adb/modules 2>/dev/null | tr '\n' ' ')"

sec "OPLUS_CHG 内核模块"
KOF=""
for p in /vendor/lib/modules/oplus_chg_v2.ko /vendor_dlkm/lib/modules/oplus_chg_v2.ko; do
    [ -f "$p" ] && { KOF=$p; break; }
done
[ -n "$KOF" ] || KOF=$(find /vendor /vendor_dlkm /system /odm -name 'oplus_chg_v2.ko' 2>/dev/null | head -n1)
kv "oplus_chg_v2.ko" "${KOF:-<未找到>}"
if [ -n "$KOF" ]; then
    kv "size"   "$(ls -l "$KOF" 2>/dev/null | awk '{print $5}')"
    kv "md5"    "$(md5sum "$KOF" 2>/dev/null | awk '{print $1}')"
    kv "vermagic" "$(strings "$KOF" 2>/dev/null | grep -m1 vermagic=)"
fi
kv "已加载" "$(grep -m1 oplus_chg /proc/modules 2>/dev/null)"

sec "KALLSYMS 目标符号"
for s in vote puc_strategy_get_data puc2_strategy_register \
         oplus_ufcs_monitor_work oplus_pps_monitor_work \
         oplus_ufcs_gauge_update_work oplus_pps_charge_allow_check \
         oplus_chg_adsp_ufcs_pdo_set; do
    hit=$(awk -v s="$s" '$3==s{print $1" "$2" "$3" "$4; exit}' /proc/kallsyms 2>/dev/null)
    if [ -n "$hit" ]; then kv "$s" "FOUND  $hit"; else kv "$s" "MISSING"; fi
done

sec "/proc/oplus-votable 节点"
if [ -d /proc/oplus-votable ]; then
    kv "存在" "YES"
    for d in /proc/oplus-votable/*; do
        [ -d "$d" ] || continue
        n=${d##*/}
        fa=$(py "$d/force_active"); fv=$(py "$d/force_val")
        printf '  [%s] force_active=%s force_val=%s\n' "$n" "${fa:-?}" "${fv:-?}"
    done
else
    kv "存在" "NO"
fi

sec "oplus_chg sysfs 关键节点"
for p in \
    /sys/class/oplus_chg/common/plc \
    /sys/devices/virtual/oplus_chg/common/plc \
    /sys/devices/virtual/oplus_chg/common/adapter_power \
    /sys/class/oplus_chg/common/adapter_power \
    /sys/class/oplus_chg/common/cpa_power \
    /sys/devices/virtual/oplus_chg/battery/mmi_charging_enable \
    /sys/devices/virtual/oplus_chg/battery/battery_log_head; do
    if [ -e "$p" ]; then kv "$p" "EXISTS => $(py "$p" | head -c 160)"; else kv "$p" "missing"; fi
done
kv "oplus_chg 目录" "$(find /sys -type d -path '*oplus_chg*' 2>/dev/null | head -n 30 | tr '\n' ' ')"

sec "POWER_SUPPLY 电池 / USB"
for d in /sys/class/power_supply/*; do
    [ -d "$d" ] || continue
    n=${d##*/}
    echo "  --- [$n] ---"
    for f in type status present online voltage_now voltage_max voltage_max_design \
             current_now current_max constant_charge_current_max constant_charge_voltage_max \
             capacity capacity_level temp health charge_type real_type charge_full charge_full_design cycle_count; do
        [ -e "$d/$f" ] && printf '    %-28s = %s\n' "$f" "$(py "$d/$f")"
    done
done

sec "电芯拓扑判定"
VMAX=""
for p in /sys/class/power_supply/battery/voltage_max \
         /sys/class/power_supply/battery/voltage_max_design \
         /sys/devices/virtual/oplus_chg/battery/voltage_max; do
    [ -r "$p" ] && { VMAX=$(py "$p"); [ -n "$VMAX" ] && break; }
done
kv "voltage_max(µV)" "$VMAX"
if [ -n "$VMAX" ] && [ "$VMAX" -gt 5500000 ] 2>/dev/null; then kv "推断" "2S"; else kv "推断" "1S"; fi
for p in /sys/class/power_supply/battery/constant_charge_voltage_max \
         /sys/devices/virtual/oplus_chg/battery/constant_charge_voltage_max; do
    [ -e "$p" ] && kv "constant_charge_voltage_max(µV)@$p" "$(py "$p")"
done

sec "热区 (shell_back / batt / chg)"
for z in /sys/class/thermal/thermal_zone*; do
    [ -d "$z" ] || continue
    t=$(py "$z/type"); tp=$(py "$z/temp")
    case "$t" in
        *shell*|*batt*|*battery*|*chg*|*charger*)
            kv "$(basename $z) [$t]" "temp=$tp emul=$([ -e $z/emul_temp ] && echo yes || echo no)" ;;
    esac
done

sec "充电状态快照"
kv "usb online"        "$(py /sys/class/power_supply/usb/online)"
kv "usb voltage_now"   "$(py /sys/class/power_supply/usb/voltage_now)"
kv "usb current_now"   "$(py /sys/class/power_supply/usb/current_now)"
kv "battery voltage_now" "$(py /sys/class/power_supply/battery/voltage_now)"
kv "battery current_now" "$(py /sys/class/power_supply/battery/current_now)"
kv "battery capacity"  "$(py /sys/class/power_supply/battery/capacity)"

sec "battery_log 头字段（若存在）"
if [ -r /sys/devices/virtual/oplus_chg/battery/battery_log_head ]; then
    echo "  HEAD: $(py /sys/devices/virtual/oplus_chg/battery/battery_log_head | head -c 400)"
    echo "  CONTENT: $(py /sys/devices/virtual/oplus_chg/battery/battery_log_content | head -c 400)"
fi

sec "SUMMARY（移植关键结论）"
echo "  model=$(getprop ro.product.model) platform=$(getprop ro.board.platform) kernel=$(uname -r 2>/dev/null)"
echo "  oplus_chg_v2.ko=${KOF:-NONE}"
echo "  /proc/oplus-votable=$([ -d /proc/oplus-votable ] && echo YES || echo NO)"
echo "  battery_log=$([ -r /sys/devices/virtual/oplus_chg/battery/battery_log_head ] && echo YES || echo NO)"
echo "  series_cells=$([ -n "$VMAX" ] && { [ "$VMAX" -gt 5500000 ] 2>/dev/null && echo 2 || echo 1; } || echo UNKNOWN)"
for s in vote puc_strategy_get_data puc2_strategy_register oplus_ufcs_monitor_work oplus_pps_monitor_work oplus_chg_adsp_ufcs_pdo_set; do
    awk -v s="$s" '$3==s{f=1} END{print "  sym "s"="(f?"Y":"N")}' /proc/kallsyms 2>/dev/null
done
echo "######## END recon ########"
