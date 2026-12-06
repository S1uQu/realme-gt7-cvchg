<#
.SYNOPSIS
    把 产物\cvchg\ 打包成可被 KernelSU / Magisk 直接刷入的模块 zip（产物\cvchg-gt7.zip）。

.DESCRIPTION
    - 目录内容（module.prop / customize.sh / service.sh / bin/ / lib/ / webroot/ ...）
      直接位于 zip 根，符合 KernelSU / Magisk 模块包结构。
    - 排除 logs/（运行期日志与充电记录不入包）。
    - 若给 -Ko，则先把该 cvchg.ko 复制为 产物\cvchg\bin\cvchg.ko 再打包。

    使用 .NET System.IO.Compression 生成 zip（等价于 zip，且能保留点文件、精确控制条目路径）。

.PARAMETER Ko
    可选。本地 cvchg.ko 路径；给出则复制为 产物\cvchg\bin\cvchg.ko。

.PARAMETER Source
    模块目录，默认 产物\cvchg。

.PARAMETER Out
    输出 zip 路径，默认 产物\cvchg-gt7.zip。

.EXAMPLE
    powershell -File tools\make-module-zip.ps1 -Ko 产物\cvchg\bin\cvchg.ko
#>
[CmdletBinding()]
param(
    [string]$Ko = "",
    [string]$Source = "",
    [string]$Out = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

if ([string]::IsNullOrWhiteSpace($Source)) { $Source = Join-Path $RepoRoot "产物\cvchg" }
if ([string]::IsNullOrWhiteSpace($Out))    { $Out    = Join-Path $RepoRoot "产物\cvchg-gt7.zip" }

function Fail($msg) { Write-Host "[FAIL] $msg" -ForegroundColor Red; exit 1 }
function Info($msg) { Write-Host "[*] $msg" }

if (-not (Test-Path $Source)) { Fail "找不到模块目录: $Source" }
$Source = (Resolve-Path $Source).Path

# --- 可选：把 -Ko 复制进 bin\cvchg.ko ---
if (-not [string]::IsNullOrWhiteSpace($Ko)) {
    if (-not (Test-Path $Ko)) { Fail "找不到 -Ko 指定的文件: $Ko" }
    $binDir = Join-Path $Source "bin"
    if (-not (Test-Path $binDir)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
    $destKo = Join-Path $binDir "cvchg.ko"
    Copy-Item -LiteralPath (Resolve-Path $Ko).Path -Destination $destKo -Force
    Info "已复制 ko -> $destKo ($((Get-Item $destKo).Length) B)"
}

# 关键文件自检（缺 module.prop 或 bin\cvchg.ko 直接报错，避免打出坏包）
$mp = Join-Path $Source "module.prop"
if (-not (Test-Path $mp)) { Fail "模块目录缺少 module.prop，不是有效模块包目录" }
$koInBin = Join-Path $Source "bin\cvchg.ko"
if (-not (Test-Path $koInBin)) {
    Write-Host "[!] 警告：bin\cvchg.ko 不存在。无内核模块的包刷入后 service.sh 会 insmod 失败。" -ForegroundColor Yellow
}

# --- 收集文件（排除 logs 目录）---
$all = Get-ChildItem -LiteralPath $Source -Recurse -File -Force
$files = $all | Where-Object { $_.FullName -notmatch '[\\/]logs([\\/]|$)' }
Info "待打包文件数：$($files.Count)（已排除 logs/）"

# --- 输出目录 ---
$outFull = [IO.Path]::GetFullPath($Out)
$outDir  = Split-Path -Parent $outFull
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
if (Test-Path $outFull) { Remove-Item -LiteralPath $outFull -Force }

# --- 用 .NET 生成 zip，条目名相对 Source，落在 zip 根 ---
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$fs  = [IO.File]::Open($outFull, [IO.FileMode]::CreateNew)
$zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
$rootLen = $Source.TrimEnd('\','/').Length
$count = 0
try {
    foreach ($f in $files) {
        $rel = $f.FullName.Substring($rootLen).TrimStart('\','/') -replace '\\','/'
        $entry = $zip.CreateEntry($rel, [System.IO.Compression.CompressionLevel]::Optimal)
        $es = $entry.Open()
        try {
            $bytes = [IO.File]::ReadAllBytes($f.FullName)
            $es.Write($bytes, 0, $bytes.Length)
        } finally { $es.Dispose() }
        $count++
    }
} finally {
    $zip.Dispose()
    $fs.Dispose()
}

$sizeKb = [math]::Round((Get-Item $outFull).Length / 1KB, 1)
Info "已生成：$outFull"
Info "条目数：$count，大小：$sizeKb KB"
Write-Host "[OK] 模块包已就绪，可经 KernelSU/Magisk 管理器刷入。" -ForegroundColor Green
exit 0
