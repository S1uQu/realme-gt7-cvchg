# cvchg @ realme GT7 — 静态校验 / 打包报告

- 生成时间：2026-12-06 20:01:08 +08:00
- 工作区：`D:\ds\https github.com aap\gt7-port`
- 校验机器：Windows 宿主；bash=`D:\Git\bin\bash.exe`，node=`D:\New Folder\node.exe`，adb=`D:\re\android\Sdk\platform-tools\adb.exe`
- 结论：**全部通过**（`.sh` 语法 / MD5 一致性 / `app.js` node 校验 / 模块 zip 结构 / deploy 全链路管道）。唯一待办：本仓暂无最终 `cvchg.ko`，编译产出后按 Runbook Step 2/3 打包刷入。

---

## 1. `bash -n` 语法校验

### 1.1 模块目录 `产物\cvchg\**\*.sh`（8 个）

| # | 文件 | 结果 |
|---|---|---|
| 1 | `产物\cvchg\bin\cvchg.sh` | `bash -n` rc=0 ✔ |
| 2 | `产物\cvchg\bin\webui.sh` | `bash -n` rc=0 ✔ |
| 3 | `产物\cvchg\customize.sh` | `bash -n` rc=0 ✔ |
| 4 | `产物\cvchg\lib\common.sh` | `bash -n` rc=0 ✔ |
| 5 | `产物\cvchg\lib\device.sh` | `bash -n` rc=0 ✔ |
| 6 | `产物\cvchg\post-fs-data.sh` | `bash -n` rc=0 ✔ |
| 7 | `产物\cvchg\service.sh` | `bash -n` rc=0 ✔ |
| 8 | `产物\cvchg\uninstall.sh` | `bash -n` rc=0 ✔ |

全部 8/8 通过，无语法错误、无 stderr 输出。

### 1.2 工具脚本 `tools\*.sh`（4 个，含本次补强的 preflight）

| # | 文件 | 结果 |
|---|---|---|
| 1 | `tools\build-gt7.sh` | `bash -n` rc=0 ✔ |
| 2 | `tools\gt7-gen-symvers.sh` | `bash -n` rc=0 ✔ |
| 3 | `tools\gt7-preflight.sh` | `bash -n` rc=0 ✔（本次已审阅补强） |
| 4 | `tools\gt7-recon.sh` | `bash -n` rc=0 ✔ |

补充：`tools\gt7-preflight.sh` 已确认 **纯 LF** 行尾（无 CRLF 对），适配设备端 mksh。

---

## 2. MD5 一致性（src vs 产物 bin）

| 文件 | MD5 | 一致 |
|---|---|---|
| `src\cvchg.sh` | `361F65B849F73D14CD811F76CBAEA024` | — |
| `产物\cvchg\bin\cvchg.sh` | `361F65B849F73D14CD811F76CBAEA024` | **SAME = True** ✔ |

结论：模块内 `bin/cvchg.sh` 与源码 `src/cvchg.sh` 字节完全一致，无漂移。

---

## 3. Node 语法校验 `webroot\app.js`

```
& "D:\New Folder\node.exe" -c "产物\cvchg\webroot\app.js"
=> node -c rc=0 ✔
```

结论：WebUI 前端 `app.js` 语法通过（无输出即无错误）。

---

## 4. 模块 zip 打包（`tools\make-module-zip.ps1`）

实跑（临时输出，未污染 `产物\`）：

```
[*] 待打包文件数：17（已排除 logs/）
[*] 已生成：<TEMP>\cvchg-zip-test.zip
[*] 条目数：17，大小：119.1 KB
[OK] 模块包已就绪
```

zip 根目录结构（节选，`module.prop` 在第一层，符合 KernelSU/Magisk 规范）：

```
bin/charger_wait
bin/cvchg.sh
bin/KERNEL_MODULE_README.txt
bin/webui.sh
customize.sh
cvchg.conf
device.local.conf
lib/common.sh
lib/device.sh
module.prop
post-fs-data.sh
README.md
service.sh
uninstall.sh
webroot/app.js
webroot/index.html
webroot/style.css
```

- ✔ `module.prop` 位于 zip 根（非子目录），可被管理器直接识别。
- ✔ `logs/` 已排除。
- ⚠ 当前 `bin\cvchg.ko` **不存在**（本仓尚无最终 .ko），脚本已给出告警；编译后 `-Ko` 注入即含模块本体。

> 未在 `产物\` 落地测试 zip，避免留下“无 .ko 的坏包”被误当成品。正式包在编译出 .ko 后由 Step 2 生成。

---

## 5. deploy-and-preflight 全链路实测（真实设备）

设备：`DEVICE_SERIAL`（在线，`get-state=device`），KernelSU 已装，
`uname -r = 6.6.118-android15-8-gb1422e39c313-abogki552867473-4k`。

用一个**哑文件**（非 ELF）代替 ko，验证 push→`su -c`→preflight→退出码解析→FAIL 分支→dmesg tail 全管道：

- ✔ `adb push` ko 与 preflight 均成功（`1 file pushed`）。
- ✔ `su -c 'sh ...; echo __RC=$?'` 正常执行，`__RC=1` 被 PowerShell 解析。
- ✔ preflight 在 dummy 上 `insmod` 报告 `Exec format error`，正确判 **FAIL**，并 tail dmesg 输出 `Invalid ELF header magic: != ELF`。
- ✔ 失败分支输出排查建议（vermagic / Unknown symbol / kprobe_ok）。
- 注：dummy 为 .ko 非法文件，FAIL 属**预期**，证明的是管道与判定逻辑正确；真实 .ko 到位后走 PASS 分支（判据 `puc_stat.$3 kprobe_ok==1`）。

前置守卫也验证：`-Ko` 指向不存在文件时，脚本在触达设备前即以 `[FAIL] 找不到本地 ko` 退出（rc=1）。

---

## 6. 节点名核对（脚本读取的路径在源码中确实存在）

对照 `src\cvchg.c`，preflight 读取的 7 个参数均为模块实际注册项：

| 参数 | 注册方式（源码行） |
|---|---|
| `full_hook` | `module_param(full_hook, bool, 0644)` L117 |
| `ladder_hook` | `module_param_cb(ladder_hook, ...)` L303 |
| `warm_hook` | `module_param_cb(warm_hook, ...)` L989 |
| `pdo_hook` | `module_param(pdo_hook, bool, 0644)` L1568 |
| `puc_stat` | `module_param_cb(puc_stat, ...)` L909（第 3 字段 = `puc_kp_ok`，L893） |
| `warm_stat` | `module_param_cb(warm_stat, ...)` L1480 |
| `pdo_stat` | `module_param_cb(pdo_stat, ...)` L1776 |

`puc_stat` 字段顺序（L889-903）：`calls patched kprobe_ok poisoned ladder_src desc_off skipped skip_reason` → `awk '{print $3}'` 取到的即 `kprobe_ok`，判定逻辑正确。

---

## 7. 交付清单

| 文件 | 状态 |
|---|---|
| `tools\gt7-preflight.sh` | 已审阅补强（root/vermagic 校验、7 节点、puc_stat 判定、trap 保证 rmmod、modinfo 缺失退化） |
| `tools\deploy-and-preflight.ps1` | 新建；push + su 执行 + PASS/FAIL + 失败 dmesg（真机管道已实测） |
| `tools\make-module-zip.ps1` | 新建；产物 zip，排除 logs，`-Ko` 注入（结构已实测） |
| `kt\VALIDATION-RUNBOOK.md` | 新建；preflight→判读→打包→刷入→日志/WebUI→回滚 |
| `kt\packaging-report.md` | 本文件 |

**唯一遗留**：`产物\cvchg\bin\cvchg.ko` 待编译产出；到位后 `make-module-zip.ps1 -Ko` 生成含模块本体的正式 zip，再按 Runbook 刷入。
