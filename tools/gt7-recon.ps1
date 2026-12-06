# =============================================================================
# gt7-recon.ps1 — Windows 侧封装：把设备探测脚本推到 realme GT7 并以 root 运行，
#                 采集完整报告，并尝试拉取 oplus_chg_v2.ko 供离线反汇编。
#
# 用法（在本目录）：
#   pwsh -File .\gt7-recon.ps1                       # 自动找单个设备
#   pwsh -File .\gt7-recon.ps1 -Serial <序列号>
#   pwsh -File .\gt7-recon.ps1 -AdbPath 'C:\platform-tools\adb.exe'
#
# 前提：手机已开启 USB 调试、已在手机上授予本机 root(adb) 授权、已装 KernelSU/Magisk。
# =============================================================================
param(
    [string]$Serial = "",
    [string]$AdbPath = "adb"
)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$reports = Join-Path (Split-Path -Parent $here) "reports"
New-Item -ItemType Directory -Force -Path $reports | Out-Null

function Die($m) { Write-Host "[X] $m" -ForegroundColor Red; exit 1 }
function Info($m){ Write-Host "[*] $m" -ForegroundColor Cyan }
function Ok($m)  { Write-Host "[+] $m" -ForegroundColor Green }

# --- 定位 adb ---
$adb = $AdbPath
if (-not (Get-Command $adb -ErrorAction SilentlyContinue)) {
    $cand = @(
        "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe",
        "$env:USERPROFILE\platform-tools\adb.exe",
        "C:\platform-tools\adb.exe"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($cand) { $adb = $cand } else { Die "找不到 adb。请安装 platform-tools，或用 -AdbPath 指定 adb.exe 路径。" }
}
Ok "adb = $adb"

# --- 选择设备 ---
$devs = & $adb devices | Select-Object -Skip 1 | Where-Object { $_ -match "\tdevice$" }
if (-not $devs) { Die "没有处于 device 状态的设备。请连接手机、开启 USB 调试并在手机上允许调试。" }
if ($Serial) { $devArg = @("-s", $Serial) }
elseif (($devs | Measure-Object).Count -eq 1) { $devArg = @("-s", ($devs[0] -split "\t")[0]) }
else { Write-Host $devs; Die "检测到多台设备，请用 -Serial 指定。" }
$sn = ($devArg[1]); Ok "设备序列号 = $sn"

# --- root 自检 ---
$who = & $adb @devArg shell "su -c id" 2>$null
if ($who -notmatch "uid=0") { Die "无法取得 root（su -c id 未返回 uid=0）。请确认 KernelSU/Magisk 已给 adb shell root。" }
Ok "root 就绪：$($who.Trim())"

# --- 推送并运行探测脚本 ---
$tmp = "/data/local/tmp/gt7-recon.sh"
Info "推送探测脚本 -> $tmp"
& $adb @devArg push (Join-Path $here "gt7-recon.sh") $tmp | Out-Null
$ts = Get-Date -Format "yyyyMMdd-HHmmss"
$out = Join-Path $reports "gt7-recon-$sn-$ts.txt"
Info "运行探测（只读，约 5-15 秒）..."
& $adb @devArg shell "su -c 'sh $tmp'" 2>&1 | Tee-Object -FilePath $out | Out-Host
Ok "报告已保存：$out"

# --- 尝试拉取 oplus_chg_v2.ko 供离线反汇编 ---
$kof = & $adb @devArg shell "su -c 'for p in /vendor/lib/modules/oplus_chg_v2.ko /vendor_dlkm/lib/modules/oplus_chg_v2.ko; do [ -f \$p ] && echo \$p && break; done'" 2>$null
if ($kof -and ($kof -match "\.ko")) {
    $kof = ($kof -split "`n")[0].Trim()
    $local = Join-Path $reports "oplus_chg_v2-$sn.ko"
    Info "拉取 $kof"
    & $adb @devArg pull $kof $local 2>&1 | Out-Null
    if (Test-Path $local) { Ok "已拉取内核模块：$local（可反汇编核对 struct 偏移）" }
} else { Write-Host "[!] 未定位到 oplus_chg_v2.ko（可能在 vendor_boot / dlkm 内，属正常）。" -ForegroundColor Yellow }

Write-Host "`n完成。把 $out 交回即可据实机数据定稿 GT7 profile。" -ForegroundColor Green
