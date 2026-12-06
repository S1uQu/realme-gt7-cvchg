<#
.SYNOPSIS
    一键把 cvchg.ko 推送到 realme GT7 并执行设备端 gt7-preflight.sh，回传 PASS/FAIL。

.DESCRIPTION
    1) adb push 本地 cvchg.ko  -> /data/local/tmp/cvchg.ko
    2) adb push gt7-preflight.sh -> /data/local/tmp/gt7-preflight.sh
    3) su -c 运行 preflight（在设备端 root 下 insmod -> 读节点 -> rmmod 还原）
    4) 打印设备端完整输出，解析 PASS/FAIL；失败时 tail dmesg。

    真实路径：adb = D:\re\android\Sdk\platform-tools\adb.exe
    默认序列号：DEVICE_SERIAL

.PARAMETER Ko
    本地 cvchg.ko 路径。默认取仓库内 产物\cvchg\bin\cvchg.ko。

.PARAMETER Serial
    设备序列号，默认 DEVICE_SERIAL。

.PARAMETER Adb
    adb 可执行文件路径，默认 D:\re\android\Sdk\platform-tools\adb.exe。

.EXAMPLE
    powershell -File tools\deploy-and-preflight.ps1 -Ko 产物\cvchg\bin\cvchg.ko
#>
[CmdletBinding()]
param(
    [string]$Ko = "",
    [string]$Serial = "DEVICE_SERIAL",
    [string]$Adb = "D:\re\android\Sdk\platform-tools\adb.exe"
)

$ErrorActionPreference = "Stop"
$RepoRoot   = Split-Path -Parent $PSScriptRoot          # tools\ 的上一层 = gt7-port
$Preflight  = Join-Path $PSScriptRoot "gt7-preflight.sh"
$DevKo      = "/data/local/tmp/cvchg.ko"
$DevScript  = "/data/local/tmp/gt7-preflight.sh"

function Fail($msg) { Write-Host "[FAIL] $msg" -ForegroundColor Red; exit 1 }
function Info($msg) { Write-Host "[*] $msg" }

# --- 参数与文件校验 ---
if ([string]::IsNullOrWhiteSpace($Ko)) {
    $Ko = Join-Path $RepoRoot "产物\cvchg\bin\cvchg.ko"
}
if (-not (Test-Path $Adb))      { Fail "找不到 adb: $Adb" }
if (-not (Test-Path $Ko))       { Fail "找不到本地 ko: $Ko （现在还没有最终 .ko 时，请用 -Ko 指定已编译产物）" }
if (-not (Test-Path $Preflight)){ Fail "找不到 preflight 脚本: $Preflight" }
$Ko = (Resolve-Path $Ko).Path
$KoSize = (Get-Item $Ko).Length
Info "adb      = $Adb"
Info "serial   = $Serial"
Info "ko       = $Ko ($KoSize B)"
Info "preflight= $Preflight"

# --- 设备连通性 ---
$state = & $Adb -s $Serial get-state 2>&1
if ($LASTEXITCODE -ne 0 -or "$state".Trim() -ne "device") {
    Fail "设备 $Serial 不可用（get-state='$state'）。请确认已连接并授权 USB 调试。"
}
Info "设备在线 ($state)"

# --- 推送 ---
Info "推送 cvchg.ko ..."
& $Adb -s $Serial push $Ko $DevKo
if ($LASTEXITCODE -ne 0) { Fail "adb push cvchg.ko 失败" }

Info "推送 gt7-preflight.sh ..."
& $Adb -s $Serial push $Preflight $DevScript
if ($LASTEXITCODE -ne 0) { Fail "adb push gt7-preflight.sh 失败" }

# --- 执行 preflight（设备端 root）并捕获退出码 ---
Info "在设备端执行 preflight（insmod -> 读节点 -> rmmod 还原）..."
# 关键：整串作为单一参数交给 adb shell；单引号保护 $? 在 su -c 内部展开
$remote = "su -c 'sh $DevScript $DevKo; echo __RC=`$?'"
$out = & $Adb -s $Serial shell $remote 2>&1

Write-Host ""
Write-Host "==================== 设备端输出 ====================" -ForegroundColor Cyan
$out | ForEach-Object { Write-Host $_ }
Write-Host "===================================================" -ForegroundColor Cyan
Write-Host ""

# --- 解析结果 ---
$text = ($out | Out-String)
$rc = $null
$m = [regex]::Match($text, '__RC=(\d+)')
if ($m.Success) { $rc = [int]$m.Groups[1].Value }

$hasOk   = $text -match '\[OK\]'
$hasBad  = $text -match '\[!!\]|\[X\]'

$pass = ($rc -eq 0) -and $hasOk -and (-not $hasBad)

if ($pass) {
    Write-Host "[PASS] preflight 通过：cvchg.ko 可 insmod，puc kprobe_ok=1，已 rmmod 还原。" -ForegroundColor Green
    exit 0
} else {
    Write-Host "[FAIL] preflight 未通过 (rc=$rc, hasOk=$hasOk, hasBad=$hasBad)。" -ForegroundColor Red
    Write-Host "---- 失败时 tail dmesg ----" -ForegroundColor Yellow
    & $Adb -s $Serial shell su -c "dmesg | tail -n 60" 2>&1 | ForEach-Object { Write-Host $_ }
    Write-Host "---- 现场自检建议 ----" -ForegroundColor Yellow
    Write-Host "  * vermagic 与 uname -r 是否一致（改内核树重编）"
    Write-Host "  * dmesg 中 'Unknown symbol' / 'disagrees about version' = 符号/Symvers 不匹配"
    Write-Host "  * kprobe_ok=0 = 锚点偏移不同，按 reports\gt7-recon-*.txt 反汇编校正"
    exit 1
}
