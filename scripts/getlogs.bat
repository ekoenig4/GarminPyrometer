@echo off
rem Copies the app log off the Montana into logs\ in this project, as
rem RuuviSensor_<date>_<time>.txt, and also as logs\latest.txt.
rem The device writes it to GARMIN\Apps\LOGS\RuuviSensor.txt.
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

set "LOG=%DRIVE%\GARMIN\Apps\LOGS\RuuviSensor.txt"
if not exist "%LOG%" (
    echo %LOG% not found. Has the app run since the last time the log was cleared?
    exit /b 1
)

if not exist "%DEST%" mkdir "%DEST%"

rem Locale-independent timestamp.
for /f %%T in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "STAMP=%%T"

copy /y "%LOG%" "%DEST%\RuuviSensor_%STAMP%.txt" >nul
if errorlevel 1 (
    echo COPY FAILED
    exit /b 1
)
copy /y "%LOG%" "%DEST%\latest.txt" >nul

echo Saved %DEST%\RuuviSensor_%STAMP%.txt
echo Also  %DEST%\latest.txt
exit /b 0
