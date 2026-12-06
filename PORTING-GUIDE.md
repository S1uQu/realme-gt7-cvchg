# PORTING-GUIDE · cvchg → realme GT7 详细移植指南

本指南面向“把一加13 版 cvchg 真正落到 realme GT7（天玑9400+ / 单电芯）上”的完整工程流程。
原则只有一条：**未在真机证实的写入，一律 fail-safe 跳过，绝不盲改。**

---

## 0. 移植总原则

原版 `cvchg.ko` 的 4 套机制全部是“运行期可逆 kprobe / 内存读写”，且设计上**零硬编码偏移**：
靠锚点符号 + 指令指纹在加载时动态解析结构偏移，解析失败就 `fail-closed` 跳过、不写任何值。
所以在 GT7 上：

- **能定位** → 自动工作（这是原版设计的红利，理论上跨平台 oplus_chg 可复用）；
- **定位不到** → 该钩子 `register_kprobe` 失败或指纹校验不通过，自动跳过，模块其余功能（votable 控流、温控）照常；
- 因此**移植的第一步不是改代码，而是 recon 探明“哪些能定位”**，再决定是否要为 GT7 补偏移。

---

## 1. 内核源码获取（构建 `cvchg.ko` 的前提）

**实机实测**（recon）：本机 `RMX6688`，`uname -r = 6.6.118-android15-8-gb1422e39c313-abogki552867473-4k`，
`oplus_chg_v2.ko` vermagic `6.6.118-android15-8-o-g71dfb4d0e829-4k` → **必须用 6.6.118 的 MediaTek 内核树**。

- 首选 `https://opensource.realme.com/` 下载 **与 `RMX6688_17.0.1.200(CN01)` 完全对应**的内核源码包
  （版本号必须对上，否则 vermagic/符号 CRC 不符、`insmod` 直接失败）。
- 参考仓：[realme-kernel-opensource/realme_GT7-AndroidV-kernel-source](https://github.com/realme-kernel-opensource/realme_GT7-AndroidV-kernel-source)
  的 `Makefile` 为 **6.1.115**——**与你这台 6.6.118 不一致**，可能是其它区域/版本分支，**不要直接用**，
  以 opensource 官网匹配你 build id 的包为准（或在该 GitHub 仓找 6.6.118 对应分支）。
- GT7 Pro（骁龙）是另一仓 [realme_GT7pro-AndroidV-kernel-source](https://github.com/realme-kernel-opensource/realme_GT7pro-AndroidV-kernel-source)（6.6.89），与天玑 GT7 无关。
- 解压后按包内 `build.config` 编译一次，生成 `<KT>/Module.symvers` 与 `<KT>/scripts/mod/modpost`。
- 真机 `uname -r` 必须与该内核包一致；构建脚本会打印 `vermagic` 供核对。

构建机：Ubuntu/WSL2，装 `clang lld llvm python3-pyelftools zip mksh nodejs`。
（`build.sh` 默认 `/usr/lib/llvm-18/bin`，可用 `LLVM_BIN` 覆盖。）

---

## 2. recon 报告怎么读 → 填 profile

跑 `tools/gt7-recon.ps1` 得到 `reports/gt7-recon-*.txt`，对照填写 `gt7-profile.env`：

| recon 段 | 关键取值 | 映射 |
|---|---|---|
| DEVICE/BUILD | model / platform / uname | `gt7-profile.env` 基础项 |
| OPLUS_CHG 模块 | ko 路径 / vermagic / md5 | 构建 vermagic 对齐；离线反汇编输入 |
| KALLSYMS | 每个 sym 的地址或 MISSING | 决定 4 套钩子能否用 |
| /proc/oplus-votable | 是否 YES + 节点清单 | 若 NO，votable 强控路径不适用（见 §6） |
| oplus_chg sysfs | plc/adapter_power/cpa_power 是否存在 | `lib/device.sh` 会自动回退，缺失则相关功能降级 |
| POWER_SUPPLY | battery voltage_max / constant_charge_voltage_max / charge_type | 定电压阈值 + 拓扑 |
| 电芯拓扑 | series_cells_guess | 应为 **1**（单电芯） |

把稳定结论粘进 `产物/cvchg/device.local.conf`（该文件本机生效，不改仓库默认）：
```
CVCHG_SERIES_CELLS=1
CVCHG_IBAT_SIGN=auto        # 若 recon 显示充电时 current_now 为正，改成 invert
```

---

## 3. 重建 cvchg.symvers 与编译

```bash
export KT=/path/to/gt7-kernel-tree
./tools/gt7-gen-symvers.sh          # 从 KT/Module.symvers 提取 alt_cb_patch_nops / memset 的 GT7 CRC
./tools/build-gt7.sh --symvers      # 编译 cvchg.ko + charger_wait，打包 产物/cvchg-*.zip
```
构建自检会打印所有 undefined 符号；**每一个都必须在 `KT/Module.symvers` 或 `src/cvchg.symvers` 中**。
若 `llvm-nm -u` 出现新符号，把它们加进 `gt7-gen-symvers.sh` 的 `SYMS` 再重建。

`build.sh` 内核树选择（`DEVICE` 环境变量）：
- `DEVICE=gt7`（默认）→ `$KB/android_kernel_common_realme_mt6993`
- 直接给 `KT=/绝对路径` 最稳，绕过命名假设。

---

## 4. 刷入前 preflight（不接管、只验证钩子）

```bash
adb push 产物/cvchg.ko /data/local/tmp/cvchg.ko
adb shell su -c 'sh /data/local/tmp/gt7-preflight.sh /data/local/tmp/cvchg.ko'
```
读法：
- `insmod OK`：vermagic / CRC / 内核版本 OK。
- `puc_stat` 第 3 字段 `kprobe_ok=1`：阶梯钩子（`puc_strategy_get_data`）在本机 oplus_chg_v2.ko 上成功挂钩。
- dmesg 里 `cvchg: ...` 行会告诉你 warm/pdo/vote 各自注册结果。
- 全程钩子默认关闭、后续 `rmmod`，不写充电节点 —— 安全。

若 `kprobe_ok=0` 或某钩子 MISSING → 进 §5 逐项核对。

---

## 5. 四个内核钩子逐项核对（用拉下来的 oplus_chg_v2.ko 反汇编）

工具：`llvm-objdump -d --no-show-raw-insn oplus_chg_v2.ko`（或 `aarch64-linux-gnu-objdump`）。
所有偏移/常量在 `src/cvchg.c` 中都有明确定义位置，改这里即可。

### 5.1 `vote`（full_hook，满充票拦截）
- 依赖符号：`vote`（LOCAL，kallsyms 可见）。recon 里 `sym vote=Y` 才可用。
- 调用约定：`vote(votable*, client*, en, val)` → `x0=votable, x1=client, x2=en, x3=val`。
- 结构偏移：`votable->name` 在 **+0x0**（`cvchg.c:vote_target_votable()`，`puc_rd_u64((void*)votable)`）。
- GT7 核对：反汇编找 `vote` 函数，确认第一句读取 `votable->name` 是 `ldr x?, [x0]`（偏移 0）。
  若 GT7 的 `votable` 结构 name 不在 +0x0，改 `vote_target_votable()` 里的 `puc_rd_u64` 偏移。
- client 名白名单：`CHG_FULL_VOTER / CHG_FULL_COOL_VOTER / CHG_FULL_WARM_VOTER`（字符串常量，用 `strings` 确认存在）。
- 若 `sym vote=N`：full_hook 直接不可用（不影响其余），可先跳过。

### 5.2 `puc_strategy_get_data`（ladder_hook，阶梯末档 voltage 抬升）
- 锚点：`puc2_strategy_register`（`cv_resolve_puc()` 用它反查真正实现 + `desc_off`）。
- 结构：阶梯行 stride **0x14（20B，5×u32）**，`row[1]`（+0x04）= `target_vbat`，见 `puc_pre()`。
- GT7 核对：`strings | grep puc2_strategy_register` / `grep puc_strategy` 确认符号；
  反汇编确认行 stride 与 `+0x04=target_vbat`（`cv_fingerprint()` 会自检，若 stride 变会在 dmesg 报 skip）。
- 若 stride 变化：改 `puc_pre()` 中 `row[5]` 读取的 `0x14` 与 `+0x04`（同时 `cv_has_stride()`）。
- 手动兜底：加载参数 `ladder_dup_delta=<delta>` 走 `symbol_name + offset` 硬指定。

### 5.3 `warm_hook`（WARM 温区 44.0 → 50.0℃ 运行期改写）
- 依赖符号：`oplus_ufcs_monitor_work` / `oplus_pps_monitor_work`（主），
  `oplus_ufcs_gauge_update_work` / `oplus_pps_charge_allow_check`（辅）。
- 指纹：`ldr + add/sub #10 + str` 的 ±1.0℃ 滞回 + `default` 回写；值域校验
  `normal_high_temp∈[400,480]`、`batt_over_high∈[480,560] 且 >500`（`warm_apply_slot_locked()`）。
- 写值：`WARM_TARGET_TEMP=500`（50.0℃），关闭/卸载还原 **440**。
- GT7 核对：`sym oplus_ufcs_monitor_work=Y` 且反汇编能匹配到 44.0→45.0 的 `#440/#450` 立即数。
  若 GT7 原厂 WARM 不是 44.0℃，改 `warm_apply_slot_locked()` 的值域与 `WARM_TARGET_TEMP`。
- 若两个主符号 MISSING：warm_hook 跳过（高温掉 5V 问题可能仍存在，但不会误写）。

### 5.4 `pdo_hook`（UFCS ADSP PDO 就绪位死锁自愈）
- 依赖符号：`oplus_chg_adsp_ufcs_pdo_set`；扫描唯一 `mov w0,#-1`（`0x12800000`）返回点。
- **GT7 实测：该符号 MISSING**（MTK `oplus_chg_v2` 无此函数，`strings` 也无 `ufcs_power_ready`）。
  → **pdo_hook 在 GT7 上不可用、也不必要**；`pdo_init_hook()` 会注册失败并跳过（dmesg 有 warn，属正常）。
  用户态对 `UFCS_CURR` 的 50mA 量化去重仍生效，不依赖该钩子。
- 若未来某 MTK 版本出现该符号，再按原逻辑核对指令即可。

> 通用：`strings reports/oplus_chg_v2-<sn>.ko | grep -E 'CHG_FULL_VOTER|puc2_strategy|oplus_ufcs_monitor_work|adsp_ufcs_pdo_set|BATT_TEMP_VOTER'
> 能一次性看四个钩子依赖的符号/字符串是否都在。`

---

## 6. 节点 / votable / 数据源差异处理

- **`/proc/oplus-votable` 缺失**（recon NO）：说明该机不走 oplus votable 强控，本模块核心不适用。
  此时只能退化为“读 + 温控记录”只读监看（把 `UFCS_ENABLE/VOOC_ENABLE/PPS_ENABLE` 全 0 不受理，
  建议直接不启用强控，仅用充电曲线记录）。
- **`battery_log_head/content` 缺失**：`lib/common.sh:read_battery_log()` 已回退到
  `lib/device.sh:cvchg_read_blog_ps()`（读标准 `power_supply` 节点拼同样 18 字段）。
  recon 里对照 `POWER_SUPPLY` 段确认字段单位/极性，必要时改 `CVCHG_IBAT_SIGN`。
- **votable 节点名不同**：改 `lib/common.sh` 的 `VOT_NODES`（活动 9 个）与 `STOCK_HANDOVER_NODES`（3 个），
  以 recon 的 `/proc/oplus-votable` 列出的真实节点为准。
- **charge_type 缺失**：`fetch()` 读到非法 `g_chgtype` 会判无效协议并旁路（安全）。若 recon 显示
  `battery/charge_type` 缺失但能从别的节点（如 `usb/real_type`/oplus 专用节点）得到，补到 `cvchg.conf` 的取值映射。

---

## 7. 电芯拓扑 / 电压 / 功率标定（GT7 关键）

- **拓扑**：GT7 = 单电芯(1S)。`lib/device.sh` 置 `CVCHG_SERIES_CELLS=1`；
  `common.sh:cap_from_power()` 对 1S 把功率→电流 **×2**（2S 不缩放）。
- **电压阈值**：全部为单芯 mV。用 recon 的 `constant_charge_voltage_max`（µV/1000=mV）校准：
  - `SETPOINT / PPS_SETPOINT / FV_TARGET` ≤ 电芯 CV 上限；
  - `HARD_RED / FAILSAFE` 略高于 SETPOINT 但 **不得超电芯上限**（否则真过压）；
  - `VOLT_MAX/WARN_ZONE/STOP_ZONE` 相对 SETPOINT 设。
  - 若 GT7 电芯 CV 与 4560 差异大（如 4500 或 4530），必须整组下调，见 `docs`/`cvchg.conf` 注释。
- **功率/电流**：`CAP_MAX / PPS_CAP_MAX` 默认保守；接原装 100W 头，recon 看 `adapter_power`
  与实测 `ibat`，按 `cap_from_power` 表与 ×2 缩放估算目标，再逐档实测收敛。**先低后高，观察温度与不掉压。**

---

## 8. 刷入 / 验证 / 回滚

1. 刷 `产物/cvchg-*.zip` → 重启。开机后 `service.sh` 会 `insmod cvchg.ko` 并按配置启用钩子。
2. 观察：`/data/adb/modules/cvchg/logs/cvchg.log`，WebUI 总览的钩子状态徽标
   （`puc_stat/warm_stat/pdo_stat`）；充电曲线 CSV。
3. 逐协议验证：先 UFCS 头，再 PPS 头；确认 `ENGAGE`、温控、`FAILSAFE` 锁存、拔插释放均正常。
4. 出问题回滚：
   - 管理器卸载（走 `uninstall.sh`：停服→清钩子→还原壳温→`rmmod`→释放节点）；
   - 或 `adb shell su -c 'rmmod cvchg; rm -rf /data/adb/modules/cvchg; reboot'`。
   - 极端：安全模式 / recovery 删除 `/data/adb/modules/cvchg`。

---

## 9. 待办核对清单（移植完成前逐条勾）

- [x] `sym vote=Y`（GT7 实测 Y，votable->name 假定 +0x0，preflight 复核）
- [x] `sym puc2_strategy_register=Y`（GT7 实测 Y；stride/target_vbat 由 `cv_fingerprint` 自检）
- [x] `sym oplus_ufcs_monitor_work / oplus_pps_monitor_work=Y`（GT7 实测 Y）
- [x] `sym oplus_chg_adsp_ufcs_pdo_set=N`（GT7 实测缺失，pdo_hook 跳过即可，非阻塞）
- [x] `/proc/oplus-votable` = YES，9+3 节点名核对无误（实测齐全）
- [x] `battery_log` = YES（实测存在，列结构一致）
- [ ] `series_cells=1` 已确认；电压阈值按 `constant_charge_voltage_max`(4.71V) 校准且不超电芯上限
- [ ] 用 6.6.118 MTK 内核树编译 → `insmod` OK，preflight `kprobe_ok=1`
- [ ] UFCS/PPS 实充 `ENGAGE` 正常，高温/FAILSAFE/拔插释放正常
- [ ] 回滚路径实测可恢复原厂
