@echo off
rem Fetches everything off the Montana in one go: the app/crash logs
rem (getlogs.bat) and the activity FIT files plus the FIT check (getfit.bat).
rem Both steps always run; the exit code is non-zero if either failed.
rem Usage: getall.bat [drive letter, e.g. E]  (overrides MONTANA_DRIVE in the two scripts)

setlocal

echo === Logs ===
call "%~dp0getlogs.bat" %1
set "LOGS_RC=%ERRORLEVEL%"
echo.

echo === FIT files ===
call "%~dp0getfit.bat" %1
set "FIT_RC=%ERRORLEVEL%"
echo.

if not "%LOGS_RC%"=="0" echo getlogs failed (exit %LOGS_RC%)
if not "%FIT_RC%"=="0" echo getfit/checkfit reported a problem (exit %FIT_RC%)

if not "%LOGS_RC%"=="0" exit /b %LOGS_RC%
exit /b %FIT_RC%
