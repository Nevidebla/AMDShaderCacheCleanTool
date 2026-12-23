param(
    [string]$AmdRoot = (Join-Path $env:LOCALAPPDATA 'AMD')
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

# 只清理 AMD 驱动缓存目录中“最后访问时间早于 N 天”的文件（超过 N 天没被调用）；
# 不删除目录本身，不碰 D3DSCache / Steam 等其他缓存。

$cacheNames = @('DxCache', 'DxcCache', 'VkCache', 'DX9Cache', 'OglCache', 'GLCache')

function Format-Size {
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N1} MB' -f ($Bytes / 1MB)) }
    return ('{0:N0} KB' -f ($Bytes / 1KB))
}

Write-Host ''
Write-Host '===== AMD 着色器缓存清理 ====='
Write-Host "扫描目录：$AmdRoot"

$scan = @()
foreach ($n in $cacheNames) {
    $d = Join-Path $AmdRoot $n
    if (-not (Test-Path -LiteralPath $d)) { continue }
    $files = @(Get-ChildItem -LiteralPath $d -Recurse -File -Force -ErrorAction SilentlyContinue |
        Where-Object { ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0 })
    $size = 0.0
    $min = $null
    $max = $null
    if ($files.Count -gt 0) {
        $size = [double](($files | Measure-Object -Property Length -Sum).Sum)
        $min = ($files | Measure-Object -Property LastAccessTime -Minimum).Minimum
        $max = ($files | Measure-Object -Property LastAccessTime -Maximum).Maximum
    }
    $scan += [pscustomobject]@{
        Dir   = $d
        Name  = $n
        Files = $files
        Count = $files.Count
        Size  = $size
        Min   = $min
        Max   = $max
    }
}

if ($scan.Count -eq 0) {
    Write-Host "未找到 AMD 缓存目录（$AmdRoot 下没有 DxCache / DxcCache / VkCache / DX9Cache / OglCache / GLCache）。"
    exit 1
}

Write-Host ''
Write-Host '当前缓存情况：'
$all = @()
$totalSize = 0.0
foreach ($s in $scan) {
    $all += $s.Files
    $totalSize += $s.Size
    if ($s.Count -gt 0) {
        Write-Host ("  {0}：{1} 个文件，{2}，最近访问 {3:yyyy-MM-dd} ~ {4:yyyy-MM-dd}" -f $s.Name, $s.Count, (Format-Size $s.Size), $s.Min, $s.Max)
    } else {
        Write-Host ("  {0}：0 个文件" -f $s.Name)
    }
}
Write-Host ("  合计：{0} 个文件，{1}" -f $all.Count, (Format-Size $totalSize))

Write-Host ''
Write-Host '请输入天数：将删除最后访问时间早于 N 天前（超过 N 天没被调用）的缓存文件。'
Write-Host '直接回车（不输入）则取消，不删除任何文件。'
$inputDays = Read-Host '天数'
if ([string]::IsNullOrWhiteSpace($inputDays)) {
    Write-Host '已取消，未删除任何文件。'
    exit 0
}
$inputDays = $inputDays.Trim()
if ($inputDays -notmatch '^\d+$' -or [int]$inputDays -le 0) {
    Write-Host "无效输入：$inputDays（需要大于 0 的整数），未删除任何文件。"
    exit 1
}
$days = [int]$inputDays
$cutoff = (Get-Date).AddDays(-$days)

$targets = @($all | Where-Object { $_.LastAccessTime -lt $cutoff })
if ($targets.Count -eq 0) {
    Write-Host ("没有最后访问时间早于 {0:yyyy-MM-dd HH:mm} 的文件，未删除任何文件。" -f $cutoff)
    exit 0
}

$targetSize = [double](($targets | Measure-Object -Property Length -Sum).Sum)
Write-Host ''
Write-Host ("早于 {0:yyyy-MM-dd HH:mm} 的文件共 {1} 个，合计 {2}，开始清理..." -f $cutoff, $targets.Count, (Format-Size $targetSize))

$deleted = 0
$freed = 0.0
$skipped = 0
foreach ($f in $targets) {
    try {
        if ($f.LastAccessTime -ge $cutoff) { continue }
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
        $deleted++
        $freed += $f.Length
    } catch {
        $skipped++
    }
}

Write-Host ("完成：已删除 {0} 个文件，释放 {1}；跳过 {2} 个（被占用或无权限）。" -f $deleted, (Format-Size $freed), $skipped)
