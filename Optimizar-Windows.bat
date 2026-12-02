@echo off
:: Lanza Optimizar-Windows.ps1 como administrador
:: (el .ps1 tiene que estar en la misma carpeta que este .bat)

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Pidiendo permisos de administrador...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

if not exist "%~dp0Optimizar-Windows.ps1" (
    echo No encuentro Optimizar-Windows.ps1 en esta carpeta.
    pause
    exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Optimizar-Windows.ps1"
pause
