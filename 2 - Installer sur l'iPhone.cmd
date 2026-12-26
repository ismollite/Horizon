@echo off
chcp 65001 >nul
title Horizon - installation sur l'iPhone
cd /d "%~dp0iphone"
wsl -d Ubuntu-24.04 -u root -- bash outils/construire.sh installer
if errorlevel 1 (echo.& echo   Arret avant la fin. Copie le message ci-dessus pour demander de l'aide.) else (echo.& echo   Horizon est sur ton iPhone.)
pause
