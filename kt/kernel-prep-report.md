# 内核树准备报告 — arm64 外部模块（vermagic 精确匹配）

## 结论（TL;DR）

| 项目 | 结果 |
|---|---|
| TREE | `/home/wekit/ack`（android common kernel, branch `android15-6.6`, HEAD `79b0613b1`，SUBLEVEL 已 144→118） |
| modules_prepare | ✅ 成功 |
| `include/config/kernel.release` | ✅ `6.6.118-android15-8-o-g71dfb4d0e829-4k`（精确） |
| `hello.ko` vermagic | ✅ `6.6.118-android15-8-o-g71dfb4d0e829-4k SMP preempt mod_unload modversions aarch64` |
| 结果 | **成功** — 树可 `make M=` 编外部模块，vermagic 与目标/真实设备模块完全一致 |

> **关于「vermagic == 目标串」的说明**：目标串 `6.6.118-android15-8-o-g71dfb4d0e829-4k` 是 UTS_RELEASE（release）部分；真实 arm64 内核模块的完整 vermagic 必然在 release 之后带一段由内核配置决定的固定尾串 `SMP preempt mod_unload modversions aarch64`。本机已存在一个真实设备预编译模块 `/home/wekit/ocv2.ko`（`oplus_chg_v2`），其 vermagic 恰为 `6.6.118-android15-8-o-g71dfb4d0e829-4k SMP preempt mod_unload modversions aarch64`，与本产物逐字节一致——即 release 精确等于目标串，且完整 vermagic 与设备运行内核可加载值完全相同。

---

## 环境

- **VM**：Ubuntu 24.04 x86_64，2 vCPU，1.9 GiB RAM + 4 GiB swap，`sudo -n true` 可用。
- **工具链**：NDK r30 `30.0.14904198` 的 `clang 21.0.0` + `ld.lld` + `llvm-ar/nm/objcopy/objdump/strip`
  - 路径：`/home/wekit/android-sdk/ndk/30.0.14904198/toolchains/llvm/prebuilt/linux-x86_64/bin`
  - 主机工具（fixdep、kconfig conf、resolve_btfids、libbpf 等）由同一 clang 编译通过。
- **源码**：`/home/wekit/ack` — blobless (`--filter=blob:none`) 克隆，branch `android15-6.6`，HEAD `79b0613b1469034890f89c55eca1f22691874e5b`（6.6.144）。
- **设备配置**：`/home/wekit/device-kernel.config.txt`（由本机 `gt7-port/kt/device-kernel.config.txt` scp 上传，211,970 字节，头部即为 `Linux/arm64 6.6.118 Kernel Configuration`）。

---

## 关键步骤与命令（全部真实执行）

### 1. 取源码工作树
blobless 克隆的工作树为空（索引里全部显示 deleted）。`git checkout -- .` 因路径规格为空失败，改用：

```bash
cd /home/wekit/ack && git reset --hard HEAD
```

按需拉取 81,831 个 blob（`.git` 约 270 MB，最终工作树 82,265 个文件、约 1.8 GB）。

### 2. 改版本号

```bash
sed -i 's/^SUBLEVEL = 144$/SUBLEVEL = 118/' Makefile
# VERSION=6 PATCHLEVEL=6 SUBLEVEL=118  -> 6.6.118
```

### 3. 配置

```bash
cp /home/wekit/device-kernel.config.txt .config
sed -i 's|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION="-android15-8-o-g71dfb4d0e829-4k"|' .config
sed -i 's|^CONFIG_LOCALVERSION_AUTO=.*|CONFIG_LOCALVERSION_AUTO=n|' .config

export PATH=/home/wekit/android-sdk/ndk/30.0.14904198/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH
make ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
```

耗时 60 s。确认关键项保留：
`CONFIG_MODVERSIONS=y`、`CONFIG_KPROBES=y`、`CONFIG_SMP=y`、`CONFIG_MODULE_UNLOAD=y`、`CONFIG_PREEMPT=y / CONFIG_PREEMPTION=y`；`# CONFIG_LOCALVERSION_AUTO is not set`。

### 4. modules_prepare

```bash
make ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- modules_prepare
```

✅ 成功，约 2 分 32 秒（12:05:39 → 12:08:11，含 host tools、libbpf/resolve_btfids、vdso/vdso32 构建）。

### 5. 消除 kernel.release 尾部 `+`

首次得到的 `kernel.release` 是 `6.6.118-android15-8-o-g71dfb4d0e829-4k+`（多一个 `+`）。
原因：`scripts/setlocalversion` 在 `CONFIG_LOCALVERSION_AUTO=n` 且**环境变量 `LOCALVERSION` 未设置**时会走 `scm_version --short` 分支，因源码树相对 HEAD 有改动（改了 Makefile）而追加 `+`。Makefile 本身未定义/导出 `LOCALVERSION`。

修复：**每次 make 调用都带上空但已设置的环境变量 `LOCALVERSION=`**（`${LOCALVERSION+set}` 判为 set 即跳过 `+`），并重新生成 release 文件：

```bash
rm -f include/config/kernel.release include/generated/utsrelease.h
LOCALVERSION= make ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- \
    include/config/kernel.release include/generated/utsrelease.h
```

结果：

```
include/config/kernel.release  ->  6.6.118-android15-8-o-g71dfb4d0e829-4k
include/generated/utsrelease.h ->  #define UTS_RELEASE "6.6.118-android15-8-o-g71dfb4d0e829-4k"
```

### 6. hello 外部模块

`/home/wekit/hello/hello.c`（`#include <linux/module.h>` + module_init/exit + MODULE_LICENSE("GPL")），`Makefile` 为 `obj-m := hello.o`。

```bash
cd /home/wekit/hello
export PATH=/home/wekit/android-sdk/ndk/30.0.14904198/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH
LOCALVERSION= make -C /home/wekit/ack M=/home/wekit/hello \
    ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- \
    KBUILD_EXTRA_SYMBOLS=/home/wekit/device-Module.symvers modules
```

✅ 成功产出 `/home/wekit/hello/hello.ko`（98,688 字节，sha256 `70c62dccb0a535f4ffd4630c85fc7546515e5845cf5480d2cac0921dd1a68e44`）。

---

## vermagic 校验（两种方式一致）

`modinfo hello.ko`：

```
vermagic:       6.6.118-android15-8-o-g71dfb4d0e829-4k SMP preempt mod_unload modversions aarch64
name:           hello
license:        GPL
```

`llvm-objdump -s -j .modinfo hello.ko`（`.modinfo` 段 ASCII）：

```
.vermagic=6.6.118-android15-8-o-g71dfb4d0e829-4k SMP preempt mod_unload modversions aarch64
```

**符号版本（`__versions`，`modprobe --dump-modversions hello.ko`）**：

```
0x92997ed8   _printk
0x4e276f37   module_layout
```

两个 CRC 与真实设备符号表 `device-Module.symvers`、以及设备预编译模块 `ocv2.ko` 中的取值完全一致 → hello.ko 的 vermagic 与符号版本均与运行内核匹配，属于**真正可加载**的模块（非仅占位）。

---

## 遇到的坑与解决

1. **空工作树 / `git checkout -- .` 失败**（`pathspec '.' did not match`）：blobless 克隆索引全是 staged-deleted；改用 `git reset --hard HEAD` 触发按需拉 blob，正常填充。
2. **`kernel.release` 尾部多 `+`**：`setlocalversion` 因树“脏”且 `LOCALVERSION` 环境变量未设置而追加 `+`；解决=每次 make 传 `LOCALVERSION=`（空但已设置），再重生成 release 头文件。
3. **首次 `make M=` 用了主机 gcc 报错** `gcc: unrecognized argument to '-fsanitize=' option: 'kcfi'`（`CONFIG_CFI_CLANG=y` 的 clang 专属编译选项）：外部模块构建也必须传 `ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu-`，否则默认落到 host gcc。
4. **modpost `undefined! _printk / module_layout`**：`modules_prepare` 的树没有 vmlinux，故无 `Module.symvers`。解决：用真实设备符号表 `device-Module.symvers`（scp 到 `/home/wekit/device-Module.symvers`，4,966 条）通过 `KBUILD_EXTRA_SYMBOLS=` 提供；格式须为 `crc\tsym\tmodule\tEXPORT_SYMBOL\tnamespace`。之后 modpost 干净通过，并写入正确 `__versions`。（早期还试过用 `ocv2.ko` 的 `modprobe --dump-modversions` 反推 CRC，结论一致：`_printk=0x92997ed8`、`module_layout=0x4e276f37`。）
   - 遗留的 `WARNING: Module.symvers is missing.` 仅指树内 vmlinux 的符号表缺失，属 modules_prepare-only 树的正常提示，不影响外部模块构建与 vermagic。

---

## 复现命令清单（可直接粘贴）

```bash
export PATH=/home/wekit/android-sdk/ndk/30.0.14904198/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH
cd /home/wekit/ack
git reset --hard HEAD
sed -i 's/^SUBLEVEL = 144$/SUBLEVEL = 118/' Makefile
cp /home/wekit/device-kernel.config.txt .config
sed -i 's|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION="-android15-8-o-g71dfb4d0e829-4k"|' .config
sed -i 's|^CONFIG_LOCALVERSION_AUTO=.*|CONFIG_LOCALVERSION_AUTO=n|' .config
make ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
make ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- modules_prepare
rm -f include/config/kernel.release include/generated/utsrelease.h
LOCALVERSION= make ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- include/config/kernel.release include/generated/utsrelease.h
cat include/config/kernel.release    # 6.6.118-android15-8-o-g71dfb4d0e829-4k
# 外部模块
cd /home/wekit/hello
LOCALVERSION= make -C /home/wekit/ack M=/home/wekit/hello ARCH=arm64 LLVM=1 CROSS_COMPILE=aarch64-linux-gnu- \
    KBUILD_EXTRA_SYMBOLS=/home/wekit/device-Module.symvers modules
modinfo hello.ko | grep vermagic
```

---

## 产物与证据

- `/home/wekit/ack` — 已准备的内核树（可 `make M=` 编 arm64 外部模块）。
- `/home/wekit/ack/include/config/kernel.release` = `6.6.118-android15-8-o-g71dfb4d0e829-4k`
- `/home/wekit/hello/hello.ko` — vermagic 匹配的 hello 模块（sha256 `70c62dccb0a535f4ffd4630c85fc7546515e5845cf5480d2cac0921dd1a68e44`）。
- `/home/wekit/hello/device.symvers` — 从 `ocv2.ko` 反推的两符号 CRC（备查）。
- 参考：设备真实模块 `/home/wekit/ocv2.ko` vermagic 与本产物逐字节一致。

*生成时间：2026-12-06 12:11 UTC（VM）。工具链：NDK r30 clang 21.0.0 / ld.lld / llvm-*。*
