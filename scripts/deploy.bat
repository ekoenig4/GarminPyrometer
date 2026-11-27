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

echo Copying to %DRIVE%\GARMIN\Apps\RuuviSensor.prg
copy /y "%PRG%" "%DRIVE%\GARMIN\Apps\RuuviSensor.prg"
if errorlevel 1 (
    echo COPY FAILED
    exit /b 1
)
echo DEPLOY OK. Eject the Montana before unplugging it.
exit /b 0
