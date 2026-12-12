#!/system/bin/sh
SKIPUNZIP=0
_ver=$(awk -F= '$1=="version"{print $2; exit}' "$MODPATH/module.prop" 2>/dev/null | tr -d '\r ')
[ -n "$_ver" ] || _ver="cvchg"
ui_print "- 恒压充电模块 ${_ver} UFCS、PPS 多协议恒压充电加速 (realme GT7 / 天玑9400+ / 单电芯)"
ui_print "- 支持 UFCS、PPS 协议自适应功率恒压充电加速，智能温控，充电协议控制，充电曲线记录"
ui_print "- 首次使用请先在模块 WebUI 或 tools/gt7-recon 探测本机节点后微调参数"

_modpath_norm=${MODPATH%/}
if [ -n "$_modpath_norm" ] && [ "$_modpath_norm" != "/data/adb/modules/cvchg" ]; then
    if [ -f /data/adb/modules/cvchg/cvchg.conf ]; then
        ui_print "- 保留已有配置: cvchg.conf"
        cp -af /data/adb/modules/cvchg/cvchg.conf "$MODPATH/cvchg.conf"
    fi
    if [ -d /data/adb/modules/cvchg/logs ]; then
        ui_print "- 保留历史日志与充电记录: logs/"
        mkdir -p "$MODPATH/logs"
        cp -af /data/adb/modules/cvchg/logs/. "$MODPATH/logs/" 2>/dev/null
        # 清理瞬态锁与运行期状态文件，保留 cvchg.log* 与全部 .csv/.csv.gz
        rm -rf "$MODPATH/logs/.cvchg.lock" \
               "$MODPATH/logs/.service.lock" \
               "$MODPATH/logs/.conf.lock" \
               "$MODPATH/logs"/.*.lock.stale.* 2>/dev/null
        rm -f "$MODPATH/logs/.ht_hold" \
              "$MODPATH/logs/.thermal" \
              "$MODPATH/logs/.state" \
              "$MODPATH/logs/.shell_inject" \
              "$MODPATH/logs/.thermal.tmp."* \
              "$MODPATH/logs/.state.tmp."* 2>/dev/null
    fi
fi

# --- 一次性迁移：修正 2026.12.12 误引入的 VOTABLE_DIV=2（会把写入电流减半→功率腰斩到 ~30W）---
_CONF="$MODPATH/cvchg.conf"
if [ -f "$_CONF" ] && grep -qE '^[[:space:]]*VOTABLE_DIV=2[[:space:]]*$' "$_CONF"; then
    ui_print "- 迁移配置: VOTABLE_DIV=2 -> 1 (修复功率偏低)"
    sed -i 's/^[[:space:]]*VOTABLE_DIV=2[[:space:]]*$/VOTABLE_DIV=1/' "$_CONF" 2>/dev/null || \
        { awk '{ if ($0 ~ /^[[:space:]]*VOTABLE_DIV=2[[:space:]]*$/) print "VOTABLE_DIV=1"; else print }' "$_CONF" > "$_CONF.mig" && mv -f "$_CONF.mig" "$_CONF"; }
fi

set_perm_recursive "$MODPATH/bin" 0 0 0755 0755
[ -f "$MODPATH/bin/cvchg.ko" ] && set_perm "$MODPATH/bin/cvchg.ko" 0 0 0644
[ -d "$MODPATH/lib" ] && set_perm_recursive "$MODPATH/lib" 0 0 0755 0644
[ -d "$MODPATH/webroot" ] && set_perm_recursive "$MODPATH/webroot" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
[ -f "$MODPATH/uninstall.sh" ] && set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/cvchg.conf" 0 0 0644
