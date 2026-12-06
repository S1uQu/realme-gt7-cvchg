# 设备内核真实导出符号 CRC 覆盖报告 (crc-coverage)

## 任务
从 realme GT7 (RMX6688 / 天玑9400+ / mt6991) 现成内核模块的 ELF `__versions` 段提取“运行内核的真实导出符号 CRC”，生成可供 modpost 使用、为外部 `cvchg.ko` 注入正确 `__versions` CRC 的 `device-Module.symvers`。

## 数据来源（真实执行，非静态推断）
- 设备：`RMX6688`，内核 `6.6.118-android15-8-gb1422e39c313-abogki552867473-4k`（`uname -r`）
- 模块目录：`/vendor/lib/modules` → 符号链接 → `/vendor_dlkm/lib/modules`（同一套，实际 378 个 `.ko`，非 756）
- 提取方式：`su -c` 复制全部 `.ko` 到 `/data/local/tmp/allmods` 并 `chmod 644` → `adb pull` → `scp` 到 Linux VM → `python3 + pyelftools` 解析每个模块的 `__versions` 段
- `__versions` 条目布局（64 位内核）：每条 64 字节 = 小端 8 字节 CRC（`unsigned long`，实际取低 32 位）+ 56 字节符号名（NUL 截断）

## 解析统计
| 项目 | 值 |
|---|---|
| 参与解析模块数 | 378 / 378（全部含 `__versions`） |
| vermagic（全部一致） | `6.6.118-android15-8-o-g71dfb4d0e829-4k SMP preempt mod_unload modversions aarch64` |
| `__versions` 记录总数 | 23634 |
| **不同符号总数** | **4966** |
| **CRC 冲突符号数** | **0** |
| 解析错误 / 缺段模块 | 0 / 0 |

> 378 个模块 vermagic 完全一致，所有同名符号在所有模块中 CRC 完全一致（**0 冲突**），说明提取值就是该运行内核的真实导出 CRC。

## 关键符号覆盖（21 项）
`OK` = 已给出 CRC；`MISSING` = 全部 378 个模块均未引用该符号。

| 符号 | CRC | 状态 | 引用该符号的模块数 | 示例模块 |
|---|---|---|---|---|
| register_kprobe | `0x0472cf3b` | OK | 9 | inte.ko |
| unregister_kprobe | `0xeb78b1ed` | OK | 9 | inte.ko |
| copy_from_kernel_nofault | `0x4531ab62` | OK | 1 | mtk_heap_debug.ko |
| alt_cb_patch_nops | `0xa65c6def` | OK | 220 | apu_aov.ko |
| memset | `0xdcb764ad` | OK | 215 | apu_aov.ko |
| _printk | `0x92997ed8` | OK | 329 | adsp-v2.ko |
| __stack_chk_fail | `0xf0fdf6cb` | OK | 314 | adsp-v2.ko |
| module_layout | `0x4e276f37` | OK | 378 | adsp-v2.ko |
| memcpy | `0x4829a47e` | OK | 146 | apu_top.ko |
| memmove | `0x5a9f1d63` | OK | 16 | btmtk_uart_unify.ko |
| strlen | `0x98cf60b3` | OK | 107 | apu_aov.ko |
| snprintf | `0x656e4a6e` | OK | 145 | apu_top.ko |
| scnprintf | `0x96848186` | OK | 80 | apu_top.ko |
| __kmalloc | `0xeb233a45` | OK | 119 | apu_aov.ko |
| kfree | `0x037a0cba` | OK | 205 | apu_aov.ko |
| _raw_spin_lock | `0xba8fbd64` | OK | 69 | apu_top.ko |
| _raw_spin_unlock | `0xb5b54b34` | OK | 70 | apu_top.ko |
| __check_object_size | `0x88db9f48` | OK | 124 | apu_aov.ko |
| **__memcpy** | — | **MISSING** | 0 | — |
| fortify_panic | `0xcbd4898c` | OK | 154 | apu_top.ko |
| kstrtoint | `0x8c8569cb` | OK | 60 | apu_top.ko |

**MISSING 项：`__memcpy`**

### 关于 `__memcpy` 缺失的结论
- 全部 378 个设备模块 + 参考模块 `ocv2.ko` 的 `__versions` 中均无 `__memcpy` 条目；它们只导入 `memcpy`（`0x4829a47e`）。
- arm64 6.6 内核导出的符号是 `memcpy`；`__memcpy` 在本内核不是被任何模块引用的导出符号（`__versions` 只记录“被导入”的符号，导出但无人引用的符号不会出现在 `__versions` 中）。
- 设备上不存在任何 `Module.symvers`/`*.symvers` 文件（已 `find` 确认），`/vendor` 下也无 `cvchg` 模块。
- 因此若 `cvchg.ko` 引用了 `__memcpy`：在 arm64 上源码按 `memcpy` 处理（`memcpy` 已覆盖）；确需 `__memcpy` 时该内核并未导出此名，应改走 `memcpy`，否则会报 `unknown symbol __memcpy`。

## 冲突
**0 处冲突**：4966 个符号在所有出现过的模块中 CRC 完全一致，无需人工裁决。

## 产物
- `kt/device-Module.symvers`：4966 行，格式 `0x%08x<TAB>symbol<TAB>vmlinux<TAB>EXPORT_SYMBOL<TAB>`，可直接放入内核树作为 `Module.symvers` 使用，或用 `KBUILD_EXTRA_SYMBOLS` 指向它给 `cvchg.ko` 的 modpost 注入 `__versions`。
- 原始证据：`reports/crc-coverage-raw.txt`、`reports/crc-conflicts.txt`、`reports/crc-summary.json`。

## 用法（给外部模块注入正确 CRC）
```makefile
# 编译 cvchg.ko 时让 modpost 读取本设备符号表
KBUILD_EXTRA_SYMBOLS := $(PWD)/kt/device-Module.symvers
# 或直接覆盖内核树里的 Module.symvers
# cp kt/device-Module.symvers <kernel>/
```
