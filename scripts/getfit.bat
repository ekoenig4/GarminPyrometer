@echo off
rem Copies the activity FIT files off the Montana (GARMIN\Activities) into
rem logs\fit\ (files already there are skipped), then checks the newest one for
rem the RuuviSensor developer fields with checkfit.py.
rem Usage: getfit.bat [drive letter, e.g. E]  (overrides MONTANA_DRIVE)

setlocal

rem Drive letter of the Montana (e.g. D). Leave empty to auto-detect.
set "MONTANA_DRIVE=D"

set "DEST=%~dp0..\logs\fit"
set "DRIVE="

if not "%~1"=="" (
    set "DRIVE=%~1:"
) else if defined MONTANA_DRIVE (
    set "DRIVE=%MONTANA_DRIVE%:"
) else (
    for %%D in (D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
        if not defined DRIVE if exist "%%D:\GARMIN\Activities\" set "DRIVE=%%D:"
    )
)

if not defined DRIVE (
    echo No Garmin device found: no drive with GARMIN\Activities. Is the Montana connected?
    exit /b 1
)

set "SRC=%DRIVE%\GARMIN\Activities"
if not exist "%SRC%\" (
    echo %SRC% not found.
    exit /b 1
)

if not exist "%DEST%" mkdir "%DEST%"

set "COUNT=0"
for %%F in ("%SRC%\*.fit") do (
    if exist "%DEST%\%%~nxF" (
        echo Already have: %%~nxF
    ) else (
        copy /y "%%F" "%DEST%\" >nul
        echo Copied: %%~nxF
        set /a COUNT+=1
    )
)
echo %COUNT% new file(s) in %DEST%
echo.

python -m pip show garmin-fit-sdk >nul 2>&1 || python -m pip install --user --quiet garmin-fit-sdk
python "%~dp0checkfit.py"
exit /b %ERRORLEVEL%
