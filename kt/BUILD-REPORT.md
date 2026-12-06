# cvchg @ realme GT7 — 构建与验证报告（BUILD-REPORT）

- 目标机：realme GT7 基础版 **RMX6688** / 天玑9400+（mt6991）/ Android 17·realme UI 17 / KernelSU 3.3.1
- 运行内核：`6.6.118-android15-8-gb1422e39c313-abogki552867473-4k`
- 构建日期：2026-12-06
- 结论：**成功产出可加载的 `cvchg.ko`，并在真机 insmod 通过，puc/vote/warm 四钩子全部注册（pdoc 如预期跳过）。**

## 1. 关键难点与破局
- 官方未发布 6.6.118(RMX6688 2026-11 ROM) 内核源码（开源站不可达；GitHub `realme-cn_gt7-AndroidV-kernel-source` 仅 6.6.50；`realme_GT7`(海外) 6.1.115）。
- 破局方案：**GKI `android15-6.6` 源码（SUBLEVEL 改 118）+ 设备现成内核模块的 `__versions` 反推真实符号 CRC + 复刻厂商 vermagic**，无需厂商源码即可编出可加载模块。

## 2. 构建要素
| 项 | 值 |
|---|---|
| 内核树 | android common `android15-6.6`，HEAD `79b0613b1`，Makefile SUBLEVEL 144→**118** |
| 工具链 | NDK r30 clang 21.0.0 + ld.lld + llvm-*（`--target=aarch64-linux-gnu`） |
| .config | 取自设备 `/proc/config.gz`（Linux/arm64 6.6.118；MODVERSIONS=y；MODULE_SIG 非强制） |
| LOCALVERSION | `-android15-8-o-g71dfb4d0e829-4k`（AUTO=n）→ kernel.release 精确 |
| 符号 CRC | `kt/device-Module.symvers`（378 个设备模块 378/378 含 __versions → **4966 符号，0 冲突**） |
| 产物 vermagic | `6.6.118-android15-8-o-g71dfb4d0e829-4k SMP preempt mod_unload modversions aarch64`（与 ocv2.ko 一致） |

## 3. cvchg.ko 校验（lead 亲验）
- 大小 299,984 B；无未解析符号；**无 `__memcpy`**（`-U_FORTIFY_SOURCE` 生效，走 `memcpy`）。
- `__versions` 11 条，CRC 与设备真实值逐条相等（BAD=0）：

| 符号 | CRC |
|---|---|
| register_kprobe | 0x0472cf3b |
| unregister_kprobe | 0xeb78b1ed |
| memcpy | 0x4829a47e |
| memset | 0xdcb764ad |
| _printk | 0x92997ed8 |
| __stack_chk_fail | 0xf0fdf6cb |
| alt_cb_patch_nops | 0xa65c6def |
| kstrtoint | 0x8c8569cb |
| param_ops_bool | 0x327f4ed5 |
| param_ops_int | 0xa8d76d3d |
| module_layout | 0x4e276f37 |

## 4. 真机 preflight（insmod，钩子默认关，只读验证）
```
insmod OK
cvchg: anchor ok get_data=... desc_off=0x378
cvchg: puc kprobe @ ... (src=1 desc_off=0x378)
cvchg: vote kprobe @ ...
cvchg: warm ufcs_mon @ ...(nh=0xc24 def=0xbe4) ufcs_gw @ ...(0x5e4/0x5a4)
cvchg: warm pps_mon @ ...(0x7ec/0x7a8) pps_ac @ ...(0x980/0x93c)
cvchg: pdo 跨版本指纹未匹配，跳过（本机无 oplus_chg_adsp_ufcs_pdo_set）
cvchg: ready (puc=1 vote=1 warm_ufcs=1/1 warm_pps=1/1 pdo=0)
puc_stat = 0 0 1 0 1 888 0 0   → kprobe_ok=1  PASS
warm_stat = 1 0 0 0 1 ...       → u_ok=1 p_ok=1
rmmod OK 全部还原
```
→ **四套机制的结构偏移在本机全部自动定位成功**（desc_off=0x378；warm 各 nh/def 偏移均命中）。pdo 因 MTK 无该符号跳过（不影响）。

## 5. 交付
- 可刷模块包：`产物/cvchg-gt7.zip`（含 `bin/cvchg.ko`，270KB）
- 模块本体：`产物/cvchg/bin/cvchg.ko`（md5 `F3E445870B706331177DFC584793ED31`）
- 记录：本文件、`kt/kernel-prep-report.md`、`kt/crc-coverage.md`、`kt/packaging-report.md`、`kt/VALIDATION-RUNBOOK.md`、`reports/`

## 5.1 刷入结果（2026-12-06 已刷入并重启）
- 用 `ksud module install` 安装（初次因 `.sh` 为 CRLF 失败，已全部转 LF 后重装成功）。
- 重启后模块自动激活：`/data/adb/modules/cvchg` 存在、`cvchg` 已 insmod、`service.sh`+`cvchg.sh` 均在跑。
- 实时状态：`puc_stat=0 0 1 0 1 888`（kprobe_ok=1）、`warm_stat=1 1 1 440 1 …`（UFCS WARM 钩子已接管，calls/patched 递增）。
- 修掉 `device.sh` 一处 `$(_dm)`→`$_dm` 小 bug（显示性，已热更新并重建 zip）。

## 6. 剩余（需用户实充验证）
preflight 只证明“能加载+钩子能挂”。真正的恒压控流/温控/FAILSAFE 需**插 100W 原装（UFCS/PPS）头**后由 service.sh 启动 cvchg.sh 进入 ENGAGE 才能验证；当前 5V 慢充(charge_type=1)本就会旁路。建议首刷后先小电流、盯 `logs/cvchg.log` 与 WebUI。

## 7. 收尾与显示层修复（v1.24.5-gt7.2）
- **修复 WebUI 功率“2 倍”**：`webui.sh`(PACK_MW/会话峰值统计) 与 `app.js`(曲线) 原写死 `2×`，改为按电芯拓扑（GT7 单芯=×1）。实测那条 UFCS 快充会话峰值由 149.0W 校正为 **74.5W**（真实值，峰值电流 16.3A 不变）。
- **修复标题型号**：`index.html` 副标题 `PJZ110` → `realme GT7 · RMX6688`。
- **禁用 pdo 尝试与日志**：`cvchg.sh` 启用 pdo 前先读 `pdo_stat.ok`，本机无该符号(ok=0)整段跳过；实测自重启后 `PDO_HOOK` 事件 0 条、`pdo_hook=0`（其它机型 ok=1 行为不变）。
- 版本升 **v1.24.5-gt7.2**；最终包 `产物/cvchg-gt7.zip`。
- **实充验证**：20:17:42 日志 `ENGAGE type=15 cap=9100 target=2892` + `FULL_HOOK/LADDER_HOOK on` → UFCS 快充已实测被接管并控流。
- 说明：`THERMAL_TARGET` / `VOOC_ENABLE` / 电压阈值等个性化参数由用户在 WebUI 自行决定，本次未擅自改动。
