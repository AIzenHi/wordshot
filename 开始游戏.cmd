@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"
rem Find Godot 4.8: tools\godot\ here -> ..\tools\godot\ -> godot on PATH
set "GODOT_EXE="
if exist "%~dp0tools\godot\Godot_v4.8-stable_win64.exe" set "GODOT_EXE=%~dp0tools\godot\Godot_v4.8-stable_win64.exe"
if not defined GODOT_EXE if exist "%~dp0..\tools\godot\Godot_v4.8-stable_win64.exe" set "GODOT_EXE=%~dp0..\tools\godot\Godot_v4.8-stable_win64.exe"
if not defined GODOT_EXE (
  where godot >nul 2>nul
  if not errorlevel 1 set "GODOT_EXE=godot"
)
if not defined GODOT_EXE (
  echo Godot 4.8 runtime not found. Put Godot_v4.8-stable_win64.exe in tools\godot\ ^(or ..\tools\godot\^), or add godot to PATH.
  pause
  exit /b 1
)
echo Starting WORD SHOT ...
"%GODOT_EXE%" --path . --resolution 1280x720
if errorlevel 1 (
  echo.
  echo Vulkan startup failed. Try compatible mode:
  echo   Godot_v4.8-stable_win64.exe --path . --rendering-driver opengl3 --rendering-method gl_compatibility
  pause
)
endlocal
