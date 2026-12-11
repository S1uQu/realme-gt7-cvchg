# cvchg @ realme GT7 (RMX6688) — 设备端验证 / 打包 / 刷入 / 回滚 Runbook

> 适用：把一加13 充电内核模块 cvchg 移植到 realme GT7(RMX6688 / MediaTek MT6993) 后的收尾流程。
> 环境：Windows 宿主 + adb。实测设备序列号 `DEVICE_SERIAL`，KernelSU 已装，内核
> `uname -r = 6.6.118-android15-8-gb1422e39c313-abogki552867473-4k`（GKI）。
> 真实工具路径：
> - adb = `D:\re\android\Sdk\platform-tools\adb.exe`
> - bash = `D:\Git\bin\bash.exe`
> - node = `D:\New Folder\node.exe`
>
> **现状**：`产物\cvchg\bin\cvchg.ko` 已存在（299,984 字节，md5 `f3e445870b706331177dfc584793ed31`），
> 且已在真机 RMX6688 上 insmod 成功、kprobe 全部命中——Step 1/2/3 均可直接执行。

---

## 0. 组件一览

| 文件 | 作用 |
|---|---|
| `tools\gt7-preflight.sh` | 设备端运行：root 检查 → vermagic → insmod → 读 7 个节点 → 判 puc_stat.kprobe_ok → rmmod 还原 |
| `tools\deploy-and-preflight.ps1` | Windows 一键：push ko + push preflight + `su -c` 执行 + PASS/FAIL + 失败 tail dmesg |
| `tools\make-module-zip.ps1` | 把 `产物\cvchg\` 打成可刷入模块 zip（排除 logs，可选 `-Ko` 注入 cvchg.ko） |
| `产物\cvchg\` | KernelSU/Magisk 模块源目录（module.prop / customize.sh / service.sh / bin / lib / webroot） |

---

## 1. 设备端预检（preflight）

目的：确认针对 GT7 内核树编译的 `cvchg.ko` 能 `insmod`，且 4 套 kprobe 在本机 `oplus_chg_v2` 上注册成功。
全程**默认关闭态**，加载后立即 `rmmod`，不写任何充电 votable / 温控节点。

### 1.1 一键执行（推荐）

```powershell
# 在 gt7-port 目录下
powershell -File tools\deploy-and-preflight.ps1 -Ko 产物\cvchg\bin\cvchg.ko
```

- `-Serial` 默认 `DEVICE_SERIAL`，换机时传入 `-Serial <别的序列号>`。
- 脚本行为：`adb push` ko 与 preflight 到 `/data/local/tmp/` → `su -c 'sh /data/local/tmp/gt7-preflight.sh /data/local/tmp/cvchg.ko'` → 打印设备端完整输出 → **PASS/FAIL**。
- 失败时自动 `adb shell su -c "dmesg | tail -n 60"` 并给出排查建议。

### 1.2 手动执行（等价，排障时用）

```powershell
$adb="D:\re\android\Sdk\platform-tools\adb.exe"
& $adb -s DEVICE_SERIAL push 产物\cvchg\bin\cvchg.ko /data/local/tmp/cvchg.ko
& $adb -s DEVICE_SERIAL push tools\gt7-preflight.sh     /data/local/tmp/gt7-preflight.sh
& $adb -s DEVICE_SERIAL shell su -c 'sh /data/local/tmp/gt7-preflight.sh /data/local/tmp/cvchg.ko; echo __RC=$?'
```

### 1.3 判读：puc_stat / warm_stat / pdo_stat

设备上参数目录：`/sys/module/cvchg/parameters/`

**puc_stat**（ladder 钩子，PPS/UFCS 阶梯表改写）字段顺序：
```
calls  patched  kprobe_ok  poisoned  ladder_src  desc_off  skipped  skip_reason
  $1     $2        $3          $4        $5          $6         $7        $8
```
- **PASS 判据：第 3 字段 `kprobe_ok == 1`** —— 表示 puc 钩子的 kprobe 在本机内核锚点上注册成功。
- `kprobe_ok=0` → 锚点偏移/符号不同，需按 `reports\gt7-recon-*.txt` 的反汇编结论校正 `g_ladder_src`/`g_desc_off` 后重编。
- `ladder_src`/`desc_off` 为解析出的目标地址与结构偏移，可用于比对 recon 结果。

**warm_stat**（WARM 温区门槛 44.0℃→50.0℃ 改写）字段顺序：
```
u_ok u_cap u_act u_orig p_ok p_cap p_act p_orig calls patched skipped
 $1   $2    $3     $4    $5   $6    $7     $8    $9     $10     $11
```
- `u_ok`(=$1)：UFCS 侧两处锚点(mon/gw)任一命中=1；`p_ok`(=$5)：PPS 侧(mon/ac)任一命中=1。
- `u_cap/p_cap`=1 表示已捕获原门槛值；`u_orig/p_orig` 为原值(应为 440 即 44.0℃)。

**pdo_stat**（UFCS ADSP `ufcs_power_ready` 就绪位死锁自愈）字段顺序：
```
ok err_off ready_rn ready_imm online_off has_exit hits recovered skipped
$1   $2      $3       $4        $5         $6       $7   $8        $9
```
- `ok`(=$1)=1 表示 pdo 钩子锚点解析成功。

**结论口径**：preflight 以 `puc_stat.$3(kprobe_ok)==1` 作为硬 PASS；warm/pdo 的 ok 位作为 `[info]` 一并打印，便于确认多套钩子是否都命中（配置固件/内核差异时可能部分命中）。

### 1.4 常见失败

| 现象 | 原因 | 处置 |
|---|---|---|
| `insmod: failed ... Exec format error` | ko 不是本机 ELF / 架构不符 / 非内核模块 | 确认是 GT7 内核树编出的 arm64 .ko |
| `insmod` 报 `Unknown symbol` / `disagrees about version of symbol` | 符号 CRC / Symvers 不匹配 | 用 GT7 的 `Module.symvers`（`tools\gt7-gen-symvers.sh`）重编 |
| `vermagic` 与 `uname -r` 不一致 | 内核版本/树不对 | 换对应 GT7 内核树重编 |
| `kprobe_ok=0` | 结构偏移/锚点不同 | 按 recon 反汇编校正偏移后重编 |
| 无 `/sys/module/cvchg/parameters` | 模块没真正加载 | 看 insmod 报错与 dmesg |

---

## 2. 打包成模块 zip

前置：已有可用的 `产物\cvchg\bin\cvchg.ko`。

```powershell
# 方式A：ko 已在 产物\cvchg\bin\cvchg.ko
powershell -File tools\make-module-zip.ps1

# 方式B：从别处注入 ko（会先复制为 产物\cvchg\bin\cvchg.ko 再打包）
powershell -File tools\make-module-zip.ps1 -Ko <本地cvchg.ko路径>
```

产出：`产物\cvchg-gt7.zip`
- zip **根目录**即模块根（`module.prop`、`customize.sh`、`service.sh`、`bin/`、`lib/`、`webroot/` …），符合 KernelSU / Magisk 结构。
- 自动**排除 `logs/`**（运行期日志与充电记录不入包）。
- 若 `bin\cvchg.ko` 缺失会告警提示（本仓当前即此状态，属预期）。

校验结构（可选）：
```powershell
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z=[System.IO.Compression.ZipFile]::OpenRead("产物\cvchg-gt7.zip"); $z.Entries.FullName; $z.Dispose()
# 期望看到 module.prop 在第一层，bin/cvchg.ko 存在
```

---

## 3. 刷入（KernelSU / Magisk）

1. 把 `产物\cvchg-gt7.zip` 传到手机（或直接 `adb push 产物\cvchg-gt7.zip /sdcard/Download/`）。
2. **KernelSU**：打开 KernelSU 管理器 → 模块 → “从本地安装” → 选 `cvchg-gt7.zip` → 安装。
   **Magisk**：Magisk 管理器 → 模块 → “从本地安装” → 选 zip → 安装。
3. 重启设备（或按管理器提示重启）。开机后 `service.sh` 自动 `insmod $MODDIR/bin/cvchg.ko`。
4. 确认已加载：
   ```powershell
   & "D:\re\android\Sdk\platform-tools\adb.exe" -s DEVICE_SERIAL shell su -c "grep '^cvchg ' /proc/modules; ls /sys/module/cvchg/parameters/"
   ```
   应看到 `/proc/modules` 中 `cvchg`，以及 **16 个参数节点**（详见 §6 附录；控制类 `full_hook`/`ladder_hook`/`warm_hook`/`pdo_hook`/`ladder_vbat`，统计类 `puc_stat`/`warm_stat`/`pdo_stat`/`full_stat`/`ladder_dup_delta`，调试/维护类 `full_debug`/`warm_debug`/`pdo_debug`/`ladder_probe`/`ladder_force`/`ladder_reset`；`ufcs_probe` 仅调试构建存在）。

---

## 4. 刷后验证：日志与 WebUI

**内核/服务日志**：`/data/adb/modules/cvchg/logs/cvchg.log`（`service.sh` 写入 insmod 结果等）
```powershell
$adb="D:\re\android\Sdk\platform-tools\adb.exe"
& $adb -s DEVICE_SERIAL shell su -c "tail -n 80 /data/adb/modules/cvchg/logs/cvchg.log"
& $adb -s DEVICE_SERIAL shell su -c "dmesg | grep -i cvchg | tail -n 30"
```
- 关注 `insmod cvchg rc=0`；`rc!=0` 说明 .ko 不被本机内核接受（回 Step 1 复现）。
- 充电记录/曲线：同目录下 `.csv` / `.csv.gz`。

**WebUI**（KernelSU 内置模块 WebUI，源在 `webroot/`）：
- KernelSU 管理器 → 模块 → `cvchg` → 打开 WebUI（由 `bin/webui.sh` + `webroot/index.html|app.js|style.css` 提供）。
- 在 WebUI 中可查看/微调参数（首次使用建议先 `tools\gt7-recon` 探测本机节点后微调 `cvchg.conf`）。
- 运行期实时统计可对照 `/sys/module/cvchg/parameters/{puc_stat,warm_stat,pdo_stat}`。

---

## 5. 回滚

按“从轻到重”三档，任选其一即可还原到原厂行为。

### 5.1 管理器卸载（首选，最干净）
- KernelSU 管理器 → 模块 → `cvchg` → 卸载（Magisk 同理）→ 重启。
- 卸载时执行 `uninstall.sh`：清钩子→kill 进程→`rmmod cvchg`→清 votable force→恢复 `mmi_charging_enable=1`。

### 5.2 命令行即时卸载（不重启，快速试错）
```powershell
$adb="D:\re\android\Sdk\platform-tools\adb.exe"
# 1) 先把 4 个钩子开关清零（交还内核）
& $adb -s DEVICE_SERIAL shell su -c "for p in full_hook ladder_hook warm_hook pdo_hook; do [ -w /sys/module/cvchg/parameters/$p ] && echo 0 > /sys/module/cvchg/parameters/$p; done"
# 2) 卸载模块
& $adb -s DEVICE_SERIAL shell su -c "rmmod cvchg; grep -q '^cvchg ' /proc/modules && echo STILL_LOADED || echo UNLOADED"
```

### 5.3 安全模式（开机异常/死循环时）
- KernelSU：管理器/Recovery 下启用 “安全模式”（或在模块目录置 `disable` 标记），下次开机不加载该模块。
- Magisk：长按音量下 + 电源进入 Magisk 安全模式，或 `adb shell su -c "touch /data/adb/modules/cvchg/disable"` 后重启，开机不加载本模块。
- 恢复：删掉 `disable` 标记 / 退出安全模式即可。

### 5.4 彻底清理残留（可选）
```powershell
& $adb -s DEVICE_SERIAL shell su -c "rm -rf /data/adb/modules/cvchg"
```

---

## 6. 附录：节点与默认值速查

| 节点 | 权限 | 默认 | 含义 |
|---|---|---|---|
| `full_hook` | rw | 0 | 抑制 PPS/UFCS 满充退出（推迟到 4560mV）；仅 ENGAGE 期由 cvchg.sh 置 1 |
| `ladder_hook` | rw | 0 | 允许改写阶梯表末档 `target_vbat`；写 0 恢复原值 |
| `warm_hook` | rw | 0 | WARM 门槛 44.0℃→50.0℃ 改写；写 0 还原 440 |
| `pdo_hook` | rw | 0 | UFCS ADSP `ufcs_power_ready` 超时死锁自愈 |
| `ladder_vbat` | rw | 4570 | 阶梯末档目标电压 mV（4400..4600；原厂 UFCS 末档值） |
| `puc_stat` | ro | — | ladder 统计（calls patched **kprobe_ok** poisoned ladder_src desc_off skipped skip_reason） |
| `warm_stat` | ro | — | warm 统计（u_ok u_cap u_act u_orig p_ok p_cap p_act p_orig calls patched skipped） |
| `pdo_stat` | ro | — | pdo 统计（ok err_off ready_rn ready_imm online_off has_exit hits recovered skipped） |
| `full_stat` | ro | — | 满充票拦截统计（vote_seen blocked **kprobe_ok**） |
| `ladder_dup_delta` | ro | 0 | puc 结构 dup 偏移（0 = 自动锚点，诊断用） |

> **调试 / 维护节点**（一般无需动）：`full_debug` / `warm_debug` / `pdo_debug`（rw，1 = verbose kmsg）、`ladder_probe`（rw，1 = 打印末档行）、`ladder_force`（rw，1 = 忽略 poison 强改，调试）、`ladder_reset`（只写 `--w`，写 1 清 poison 标志）。`ufcs_probe` 仅在调试构建（`-DCVCHG_ENABLE_UFCS_PROBE`）下注册。

> 零轮询设计：钩子空闲/异常退出/卸载均置 0，交还原厂；preflight 亦不写任何充电节点，只 `insmod`→读→`rmmod`。
