@echo off
rem WORD SHOT screenshot runner (SwiftShader Vulkan, 1280x720).
rem Self-contained: all paths are relative to this script's directory.
setlocal
cd /d "%~dp0"
set "GODOT_EXE="
if exist "%~dp0tools\godot\Godot_v4.8-stable_win64_console.exe" set "GODOT_EXE=%~dp0tools\godot\Godot_v4.8-stable_win64_console.exe"
if not defined GODOT_EXE if exist "%~dp0..\tools\godot\Godot_v4.8-stable_win64_console.exe" set "GODOT_EXE=%~dp0..\tools\godot\Godot_v4.8-stable_win64_console.exe"
if not defined GODOT_EXE if exist "%~dp0tools\godot\Godot_v4.8-stable_win64.exe" set "GODOT_EXE=%~dp0tools\godot\Godot_v4.8-stable_win64.exe"
if not defined GODOT_EXE if exist "%~dp0..\tools\godot\Godot_v4.8-stable_win64.exe" set "GODOT_EXE=%~dp0..\tools\godot\Godot_v4.8-stable_win64.exe"
if not defined GODOT_EXE (
  where godot >nul 2>nul
  if not errorlevel 1 set "GODOT_EXE=godot"
)
if not defined GODOT_EXE (
  echo Godot 4.8 runtime not found. Put Godot_v4.8-stable_win64_console.exe in tools\godot\ ^(or ..\tools\godot\^), or add godot to PATH.
  exit /b 1
)
rem SwiftShader software Vulkan ICD is optional: only set when the file ships next to the runtime.
if exist "%~dp0tools\godot\vk_swiftshader_icd.json" set "VK_ICD_FILENAMES=%~dp0tools\godot\vk_swiftshader_icd.json"
echo GODOT_EXE=%GODOT_EXE%
echo VK_ICD_FILENAMES=%VK_ICD_FILENAMES%
"%GODOT_EXE%" --path . --rendering-driver vulkan --audio-driver Dummy --resolution 1280x720 -- --shots %* > shot_run.log 2>&1
echo EXITCODE=%ERRORLEVEL%
endlocal
