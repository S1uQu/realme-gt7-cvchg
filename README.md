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

- **2026.12.11**：WebUI 精简——总览移除「智能温控」遥测面板、运行日志精简为「说明+导出」、充电会话标题改日期时间、会话列表过滤仅 1 行的碎会话；模块内归属清洗（去“二改/移植/开源”字样，仓库级保留）；日志版本横幅改日期制；Runbook 节点附录补全至 16 项；散落报告合并为「构建与移植档案」「工作记录」两份。
- **2026.12.10**：去诊断页（运行日志并入总览、底部 dock 两列）；清理壳温注入 / 旁路供电死代码；温控改用系统官方 `power_supply` 电池温度（不再被 `battery_log` 偏高 4–5℃ 误触发降流）；自动重开快充（冷却后伪插拔）；版本改日期制，配套 UI 精简与中文化。
- **v1.24.5-gt7.5**：调参页参数名改大白话，去掉英文键名与参数范围 / 小字提示。
- **v1.24.5-gt7.4**：智能温控、高温退回原厂改为**可开关（默认关闭）**；关闭时不做温度降流、不因高温退原厂，按最大功率充（更猛、也更热，风险自负）。开启后才按设定的温度/阈值工作。
- **v1.24.5-gt7.3**：适配 realme GT7 单电芯；修正功率显示、型号与日志等。

## 致谢 / 许可

- 原项目：[aapplle/op13-cvchg](https://github.com/aapplle/op13-cvchg)（作者 aapplle / 枫落1911）
- 本项目沿用 **GPL-2.0**，版权归原作者所有，详见 [LICENSE](LICENSE)。
