@echo off
rem Copies everything in GARMIN\Apps\LOGS off the Montana into
rem logs\<date>_<time>\ in this project, and refreshes logs\latest\ with the
rem same files. That includes the app logs (RuuviSensor.TXT / GarminPyrometer.TXT,
rem named after the app's .prg) and the crash logs CIQ_LOG.YML / CIQ_LOG.BAK.
rem Usage: getlogs.bat [drive letter, e.g. E]  (overrides MONTANA_DRIVE)

setlocal

rem Drive letter of the Montana (e.g. D). Leave empty to auto-detect.
set "MONTANA_DRIVE=D"

set "DEST=%~dp0..\logs"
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

set "SRC=%DRIVE%\GARMIN\Apps\LOGS"
if not exist "%SRC%\" (
    echo %SRC% not found.
    exit /b 1
)

rem Locale-independent timestamp.
for /f %%T in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%T"

set "OUT=%DEST%\%STAMP%"
mkdir "%OUT%" 2>nul
copy /y "%SRC%\*" "%OUT%\" >nul
if errorlevel 1 (
    echo COPY FAILED
    exit /b 1
)

if exist "%DEST%\latest" rmdir /s /q "%DEST%\latest"
mkdir "%DEST%\latest"
copy /y "%SRC%\*" "%DEST%\latest\" >nul

echo Saved to %OUT%
dir /b "%OUT%"
exit /b 0
