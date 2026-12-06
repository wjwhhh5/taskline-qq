@echo off
chcp 65001 >nul
setlocal

set "SCRIPT_DIR=%~dp0.."
cd /d "%SCRIPT_DIR%"

where py >nul 2>nul
if %errorlevel%==0 (
    set "PY_CMD=py -3"
) else (
    set "PY_CMD=python"
)

if not exist "%SCRIPT_DIR%\config.json" (
    %PY_CMD% "%SCRIPT_DIR%\collector.py" --init-config
)

%PY_CMD% "%SCRIPT_DIR%\collector.py" --doctor
echo.
echo 正在启动 TaskLine PC 采集器 + iPhone 网页预览服务（关闭窗口或按 Ctrl+C 停止）...
%PY_CMD% "%SCRIPT_DIR%\collector.py" --serve
pause
