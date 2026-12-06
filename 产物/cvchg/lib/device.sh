#!/system/bin/sh
# =============================================================================
# device.sh — cvchg GT7 移植版「设备档案层」
#
#   由 lib/common.sh 顶部 source（先于 VOT/BATTDIR 等默认值）。
#   职责：识别机型/平台 → 设置电芯拓扑与 oplus 节点路径 → 提供标准 power_supply 回退读源。
#   纯变量设置 + 只读探测，不写任何节点，不产生副作用。
#
#   目标设备：realme GT7（基础版 / 天玑 9400+ / 7200mAh 单电芯“泰坦电池” / 100W /
#             Android 15 · realme UI 6）。realme 与 OPPO/一加同源 oplus_chg 充电栈，
#             因此 /proc/oplus-votable 与 oplus_chg sysfs 通常存在，但需以实机探测为准。
#   兼容：一加 13（PJZ110 / 骁龙 8 Elite / 2S 双电芯）。
#
#   可在 cvchg.conf 同目录放置 device.local.conf 覆盖下列 CVCHG_* 变量（见文末）。
# =============================================================================

# ---- 机型 / 平台探测（只读）----
_dm=$(getprop ro.product.model 2>/dev/null)
_dd=$(getprop ro.product.device 2>/dev/null)
_dp=$(getprop ro.board.platform 2>/dev/null)
_dv=$(getprop ro.product.vendor.brand 2>/dev/null)
[ -n "$_dv" ] || _dv=$(getprop ro.product.brand 2>/dev/null)

# 归档机型档位：gt7 / gt7pro / op13 / generic
CVCHG_MODEL="$_dm"
CVCHG_PLATFORM="$_dp"
case "$_dm $_dd $_dp $_dv" in
    *GT7*|*gt7*|*RMX6688*|*mt6993*|*mt6991*|*Dimensity*)
        CVCHG_DEVICE=gt7 ;;
    *PJZ110*|*oneplus*|*OnePlus*|*sm8750*|*SM8750*)
        CVCHG_DEVICE=op13 ;;
    *)
        CVCHG_DEVICE=generic ;;
esac
# 若品牌为 realme 且平台非骁龙，则归为 gt7 家族
case "$_dv $_dp" in
    *realme*|*Realme*|*REALME*) case "$_dp" in *sm8750*|*SM8750*) : ;; *) CVCHG_DEVICE=${CVCHG_DEVICE/generic/gt7} ;; esac ;;
esac

# ---- 电芯拓扑（SERIES_CELLS）：1=单电芯，2=2S 双电芯 ----
# 优先用 device.local.conf 显式覆盖；否则按品牌默认 + voltage_max 自动判定。
_cells="${CVCHG_SERIES_CELLS:-}"
if [ -z "$_cells" ]; then
    case "$CVCHG_DEVICE" in
        gt7)  _cells=1 ;;   # GT7 全系为单电芯（双通道单电芯）
        op13) _cells=2 ;;   # 一加13 为 2S
        *)    _cells="" ;;
    esac
fi
# 自动判定兜底：读 power_supply 电池最高电压（µV）；>5.5V 判 2S，否则 1S
if [ -z "$_cells" ]; then
    _vmax=""
    for _p in /sys/class/power_supply/battery/voltage_max \
              /sys/class/power_supply/battery/voltage_max_design; do
        [ -r "$_p" ] && { read -r _vmax < "$_p" 2>/dev/null; break; }
    done
    case "$_vmax" in ''|*[!0-9]*) _cells=1 ;; *)
        if [ "$_vmax" -gt 5500000 ]; then _cells=2; else _cells=1; fi ;;
    esac
fi
CVCHG_SERIES_CELLS=$_cells

# ---- oplus 节点路径解析（存在性优先，逐级回退）----
pick_path() {
    # $1=变量名 $2.. = 候选路径; 取第一个存在的目录/文件
    _pname=$1; shift
    for _c in "$@"; do
        if [ -e "$_c" ]; then
            eval "$_pname=\"\$_c\""
            return 0
        fi
    done
    return 1
}

# votable 目录（模块核心；应始终为 /proc/oplus-votable）
: "${VOT:=/proc/oplus-votable}"

# 电池数据目录（battery_log 来源）
if ! pick_path CVCHG_BATTDIR \
        /sys/devices/virtual/oplus_chg/battery \
        /sys/class/oplus_chg/battery \
        /sys/class/power_supply/battery ; then
    CVCHG_BATTDIR=/sys/class/power_supply/battery
fi
BATTDIR=$CVCHG_BATTDIR

# 适配器/CP 功率节点
pick_path CVCHG_ADP \
        /sys/devices/virtual/oplus_chg/common/adapter_power \
        /sys/class/oplus_chg/common/adapter_power \
        /sys/class/power_supply/usb/input_power_limit || true
pick_path CVCHG_CPA \
        /sys/class/oplus_chg/common/cpa_power \
        /sys/class/power_supply/battery/charge_power_limit || true
ADP=${CVCHG_ADP:-/sys/devices/virtual/oplus_chg/common/adapter_power}
CPA=${CVCHG_CPA:-/sys/class/oplus_chg/common/cpa_power}

# PLC（系统旁路充电）节点
pick_path CVCHG_PLC \
        /sys/class/oplus_chg/common/plc \
        /sys/devices/virtual/oplus_chg/common/plc || true
PLC_FILE=${CVCHG_PLC:-/sys/class/oplus_chg/common/plc}

# mmi 充放电使能
MMI=$BATTDIR/mmi_charging_enable
[ -e "$MMI" ] || MMI=/sys/class/power_supply/battery/mmi_charging_enable

# battery_log 头/内容
HEADFILE=$BATTDIR/battery_log_head
CONTENTFILE=$BATTDIR/battery_log_content
if [ -f "$HEADFILE" ] && [ -f "$CONTENTFILE" ]; then
    CVCHG_BATTLOG_MODE=oplus
else
    CVCHG_BATTLOG_MODE=powersupply   # 回退标准 power_supply 读源
fi

# USB 在线
USB_ONLINE_FILE=/sys/class/power_supply/usb/online
[ -e "$USB_ONLINE_FILE" ] || USB_ONLINE_FILE=/sys/class/power_supply/usb/present

# ---- 平台能力标志 ----
case "$CVCHG_PLATFORM" in
    mt*|*MTK*|*mediatek*|*Dimensity*) CVCHG_IS_MTK=1 ;;
    *) CVCHG_IS_MTK=0 ;;
esac
[ -d "$VOT" ] && CVCHG_VOTABLE_OK=1 || CVCHG_VOTABLE_OK=0

# ---- 标准 power_supply 回退读源 ----
# 输出严格对齐 read_battery_log 的 18 字段管道顺序：
# vbat_mv|ibat_ma|ui_soc|batt_soc|batt_temp|shell_temp|wired_online|charge_type|
# wired_vbus_mv|wired_ibus_ma|fv_mv|fcc_ma|wired_icl_ma|mmi_chg|batt_rm|batt_fcc|batt_soh|adapter_id
# 说明：仅在 oplus battery_log 缺失时启用；极性/单位以实机 recon 结果校正（见 gt7-profile.env）。
_rd() { _v=""; [ -r "$1" ] && read -r _v < "$1" 2>/dev/null; printf '%s' "$_v"; }

cvchg_read_blog_ps() {
    _bp=${CVCHG_BATTDIR:-/sys/class/power_supply/battery}
    [ -d "$_bp" ] || _bp=/sys/class/power_supply/battery
    _uv=$(_rd "$_bp/voltage_now");      case "$_uv" in ''|*[!0-9]*) _uv=0;; esac
    _ua=$(_rd "$_bp/current_now");      case "$_ua" in ''|*[!0-9-]*) _ua=0;; esac
    _soc=$(_rd "$_bp/capacity");        case "$_soc" in ''|*[!0-9]*) _soc=0;; esac
    _tm=$(_rd "$_bp/temp");             case "$_tm" in ''|*[!0-9-]*) _tm=0;; esac
    _on=$(_rd /sys/class/power_supply/usb/online); case "$_on" in 0|1) ;; *) _on=0;; esac
    _vv=$(_rd /sys/class/power_supply/usb/voltage_now); case "$_vv" in ''|*[!0-9]*) _vv=0;; esac
    _ct=$(_rd "$_bp/charge_type"); case "$_ct" in ''|*[!0-9]*) _ct=0;; esac
    if [ "${CVCHG_IBAT_SIGN:-auto}" = "invert" ]; then _ua=$(( 0 - _ua )); fi
    _vbat=$(( _uv / 1000 ))            # µV -> mV
    _ibat=$(( _ua / 1000 ))            # µA -> mA（保留符号，<0=充电 与 oplus 一致）
    _vbus=$(( _vv / 1000 ))
    printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
        "$_vbat" "$_ibat" "$_soc" "$_soc" "$_tm" "$_tm" "$_on" "$_ct" \
        "$_vbus" 0 0 0 0 "$(_rd "$MMI")" 0 0 0 0
}

# ---- 可选的本地覆盖（不改仓库默认，仅本机生效）----
if [ -f "$MODDIR/device.local.conf" ]; then
    while IFS='=' read -r _k _v || [ -n "$_k" ]; do
        _k=${_k%%#*}; _v=${_v%%#*}
        # 去空白
        _k=$(printf '%s' "$_k" | tr -d ' \t\r')
        _v=$(printf '%s' "$_v" | tr -d ' \t\r')
        [ -n "$_k" ] || continue
        case "$_k" in
            CVCHG_SERIES_CELLS|CVCHG_IBAT_SIGN|CVCHG_MODEL)
                eval "$_k=\"\$_v\"" ;;
        esac
    done < "$MODDIR/device.local.conf"
fi

export CVCHG_DEVICE CVCHG_SERIES_CELLS CVCHG_PLATFORM CVCHG_IS_MTK \
       CVCHG_BATTLOG_MODE CVCHG_VOTABLE_OK BATTDIR ADP CPA PLC_FILE \
       HEADFILE CONTENTFILE MMI USB_ONLINE_FILE 2>/dev/null || true
