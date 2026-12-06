# Install or uninstall silent Windows logon background task for TaskLine PC Collector.
# Usage (PowerShell):
#   .\install_windows_startup.ps1
#   .\install_windows_startup.ps1 -Uninstall

param(
    [switch]$Uninstall
)

$ErrorActionPreference = "Stop"
$TaskName = "TaskLinePCCollector"
$CollectorDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$CollectorScript = Join-Path $CollectorDir "collector.py"

if ($Uninstall) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host "已卸载 Windows 开机自启动任务：$TaskName"
    exit 0
}

$ExeAdjacent = Join-Path $PSScriptRoot "TaskLineCollector.exe"
$ExeParent = Join-Path $CollectorDir "dist\TaskLineCollector.exe"

if (Test-Path $ExeAdjacent) {
    $Action = New-ScheduledTaskAction `
        -Execute $ExeAdjacent `
        -Argument "--no-browser" `
        -WorkingDirectory $PSScriptRoot
} elseif (Test-Path $ExeParent) {
    $Action = New-ScheduledTaskAction `
        -Execute $ExeParent `
        -Argument "--no-browser" `
        -WorkingDirectory (Split-Path $ExeParent)
} else {
    $PythonW = (Get-Command pythonw.exe -ErrorAction SilentlyContinue).Source
    if (-not $PythonW) {
        $Python = (Get-Command python.exe -ErrorAction SilentlyContinue).Source
        if (-not $Python) {
            throw "未找到 TaskLineCollector.exe 或 Python 3。"
        }
        $PythonW = $Python
    }

    $ConfigPath = Join-Path $CollectorDir "config.json"
    if (-not (Test-Path $ConfigPath)) {
        & python.exe $CollectorScript --init-config
    }

    $Action = New-ScheduledTaskAction `
        -Execute $PythonW `
        -Argument "`"$CollectorScript`" --serve" `
        -WorkingDirectory $CollectorDir
}

$Trigger = New-ScheduledTaskTrigger -AtLogOn
$Settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -RestartCount 3 `
    -RestartInterval (New-TimeSpan -Minutes 1)

Register-ScheduledTask `
    -TaskName $TaskName `
    -Action $Action `
    -Trigger $Trigger `
    -Settings $Settings `
    -Description "TaskLine QQ/WeChat PC Collector & iOS PWA Sync Service" `
    -Force | Out-Null

Start-ScheduledTask -TaskName $TaskName
Write-Host "已安装并启动 Windows 后台静默任务：$TaskName"
Write-Host "如需卸载请运行：.\install_windows_startup.ps1 -Uninstall"
