@echo off
chcp 65001 >nul
title Horizon - preparation du PC
cd /d "%~dp0iphone"
if not exist "%USERPROFILE%\.wslconfig" (echo [wsl2]& echo networkingMode=mirrored)>"%USERPROFILE%\.wslconfig"
wsl -d Ubuntu-24.04 -u root -- true >nul 2>&1
if errorlevel 1 wsl --install Ubuntu-24.04 --no-launch
if errorlevel 1 goto echec
wsl -d Ubuntu-24.04 -u root -- bash outils/installer-linux.sh
if errorlevel 1 goto echec
echo.
echo   Le PC est pret.
pause
exit /b 0
:echec
echo.
echo   Arret avant la fin. Copie le message ci-dessus pour demander de l'aide.
pause
exit /b 1
