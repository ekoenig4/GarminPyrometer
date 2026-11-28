@echo off
rem Copies the compiled bin\RuuviSensor.prg to the Garmin Montana.
rem The Montana's drive is set by MONTANA_DRIVE below (empty = look for the
rem drive that has GARMIN\Apps). The Montana must be connected in USB
rem mass-storage mode.
rem Usage: deploy.bat [drive letter, e.g. E]  (overrides MONTANA_DRIVE)

setlocal

rem Drive letter of the Montana (e.g. D). Leave empty to auto-detect.
set "MONTANA_DRIVE=D"

set "PRG=%~dp0..\bin\RuuviSensor.prg"
set "DRIVE="

if not exist "%PRG%" (
    echo %PRG% not found. Run build.bat first.
    exit /b 1
)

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
if not exist "%DRIVE%\GARMIN\Apps\" (
    echo %DRIVE%\GARMIN\Apps not found. Is the Montana connected as %DRIVE%?
    exit /b 1
)

rem The app only writes its log if LOGS\<prg name>.TXT already exists. The
rem name is that of the app as installed on the device, which is
rem GarminPyrometer (RuuviSensor.TXT is never written to).
if not exist "%DRIVE%\GARMIN\Apps\LOGS\" (
    mkdir "%DRIVE%\GARMIN\Apps\LOGS"
    echo Created folder: %DRIVE%\GARMIN\Apps\LOGS
)
rem Each deploy starts from empty app logs (.TXT emptied, rolled-over .BAK
rem deleted) so the next run's startup lines are not lost to log rollover.
rem Run getall.bat first if the old logs are still needed. CIQ_LOG.* (crash
rem logs) are kept.
type nul > "%DRIVE%\GARMIN\Apps\LOGS\GarminPyrometer.TXT"
echo Emptied log file: %DRIVE%\GARMIN\Apps\LOGS\GarminPyrometer.TXT
if exist "%DRIVE%\GARMIN\Apps\LOGS\GarminPyrometer.BAK" del /q "%DRIVE%\GARMIN\Apps\LOGS\GarminPyrometer.BAK"

echo Copying %PRG%
copy /y "%PRG%" "%DRIVE%\GARMIN\Apps\RuuviSensor.prg" >nul
if errorlevel 1 (
    echo COPY FAILED
    exit /b 1
)
echo Wrote app: %DRIVE%\GARMIN\Apps\RuuviSensor.prg
echo DEPLOY OK. Eject the Montana before unplugging it.
exit /b 0
