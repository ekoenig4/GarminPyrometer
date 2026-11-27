@echo off
rem Safely ejects the Montana: all its volumes (internal flash and SD card),
rem like "Eject" in Explorer, so it leaves USB mode and can be started while
rem still plugged in. Fails if something still has files open on it.
rem Usage: eject.bat [drive letter, e.g. E]  (overrides MONTANA_DRIVE)

setlocal

rem Drive letter of the Montana (e.g. D). Leave empty to auto-detect.
set "MONTANA_DRIVE=D"

set "DRIVE="

if not "%~1"=="" (
    set "DRIVE=%~1:"
) else if defined MONTANA_DRIVE (
    set "DRIVE=%MONTANA_DRIVE%:"
) else (
    for %%D in (D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
        if not defined DRIVE if exist "%%D:\GARMIN\Apps\" set "DRIVE=%%D:"
    )
)

if not defined DRIVE (
    echo No Garmin device found: no drive with GARMIN\Apps. Is the Montana connected?
    exit /b 1
)
if not exist "%DRIVE%\GARMIN\" (
    echo %DRIVE%\GARMIN not found. Refusing to eject, it does not look like a Garmin device.
    exit /b 1
)

rem Leave the drives themselves so they are not the "in use" directory.
cd /d "%~dp0"

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0eject.ps1" -Drive "%DRIVE%"
if errorlevel 1 (
    echo EJECT FAILED: some volumes are still present. Close anything using them and try again.
    exit /b 1
)
echo EJECTED. The Montana is released; you can start it or unplug it.
exit /b 0
