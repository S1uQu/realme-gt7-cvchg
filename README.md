# 恒压充电（cvchg · realme GT7）

面向 **realme GT7（RMX6688 / 天玑 9400+ / 单电芯）** 的恒压充电控制模块，KernelSU / Magisk 刷入。

[![Release](https://img.shields.io/github/v/release/S1uQu/realme-gt7-cvchg?style=flat-square&label=Release)](https://github.com/S1uQu/realme-gt7-cvchg/releases)
[![Device](https://img.shields.io/badge/Device-realme%20GT7%20(RMX6688)-3DDC84?style=flat-square)](https://github.com/S1uQu/realme-gt7-cvchg)
[![Root](https://img.shields.io/badge/Root-KernelSU%20%7C%20Magisk-orange?style=flat-square)](https://github.com/S1uQu/realme-gt7-cvchg)
[![License](https://img.shields.io/badge/License-GPL--2.0-green?style=flat-square)](LICENSE)

> 本仓库为**二次修改适配**（非原创）：在原项目 [aapplle/op13-cvchg](https://github.com/aapplle/op13-cvchg) 的基础上移植到 realme GT7，遵循 GPL-2.0。

## 能做什么

- 接管 **UFCS / PPS** 快充，恒压控流 + 闭环温控
- **SVOOC / PD** 交还原厂，不干扰日常快充
- 温度保护、过压红线锁存、满充自动复充
- 充电曲线记录 + WebUI（总览 / 调参 / 诊断）

## 适配机型

- **realme GT7（RMX6688，内核 6.6.118）**。其它机型请勿刷入。

## 安装

1. 到 [Releases](https://github.com/S1uQu/realme-gt7-cvchg/releases) 下载 `cvchg-gt7.zip`
2. 用 KernelSU / Magisk 管理器刷入 → 重启
3. 打开模块 WebUI 的「总览 / 调参」查看状态

## 注意

- 会加载内核模块并接管充电，存在风险，**刷机自负**。
- 建议先用默认参数，确认稳定后再微调。

## 文档导航

| 文档 | 内容 |
|---|---|
| `PORTING-GUIDE.md` | 从一加13到 realme GT7 的详细移植指南（构建 / 符号 / 内核树） |
| `kt/构建与移植档案-2026-12-06.md` | 移植期档案：当日成果 / 构建验证 / 内核树准备 / CRC 覆盖 / 打包校验 |
| `kt/工作记录-2026-12-11.md` | 2026-12-11 记录：版本收口校验 / 真机验证 / 温度节点急停诊断 / 操作审计 |
| `kt/VALIDATION-RUNBOOK.md` | 设备端验证 / 刷入 / 回滚 Runbook |
| `产物/cvchg/README.md` | 模块自带说明（随刷机包分发） |

## 更新日志

- **2026.12.16 · 修复：高电量插电后「CV 只降不升」功率偏低**
  - 修复：电量 ≥85% 时插上 UFCS 充电器，进入「CV 只降不升」后充电功率只有 2~3W 一直上不去的问题；现在会正常起步起充，再平滑进入只降不升。
  - 无需改配置，覆盖升级即可。
- **2026.12.13 · 修复：功率偏低 / 「最大充电电流」无效（重要）**
  - 根因：2026.12.12 误把 UFCS/PPS 投票值的「电荷泵 2:1 倍流」当成"电流被多算一半"，用 `VOTABLE_DIV=2` 把写入电流减半，导致 100W 头实际只有 ~30W、电流看似"锁死 9100"，`CAP_MAX` 调大也没用。
  - 修复：`VOTABLE_DIV` 恢复为 `1`（全程总线口径）。100W 头恢复 ~75W，`CAP_MAX` 限流真正生效（设多少封多少，如 6500≈55W）。
  - 老用户升级自动迁移：安装时检测到旧 conf `VOTABLE_DIV=2` 会改为 `1`；也可手动改。
- **2026.12.12**：温度源统一改用真实电芯温度（曲线/面板/温控同源）；另含 2026.12.11 的界面精简与充电曲线优化。（注：本版引入的 `VOTABLE_DIV=2` 已由 2026.12.13 修复。）
- **2026.12.11**：WebUI 精简（去「智能温控」面板、日志卡精简、会话标题改为日期时间、过滤 1 行碎会话）；充电曲线默认指标与排序优化（功率/电量/温度）；模块内去除「移植/开源」归属字样。
- **2026.12.10**：温控改用系统 `power_supply` 电池温度；自动重开快充；版本改日期制。
- **v1.24.5-gt7.3 ~ gt7.5**：适配 realme GT7 单电芯，参数界面中文化。

## 致谢 / 许可

- 原项目：[aapplle/op13-cvchg](https://github.com/aapplle/op13-cvchg)（作者 aapplle / 枫落1911）
- 本项目沿用 **GPL-2.0**，版权归原作者所有，详见 [LICENSE](LICENSE)。
