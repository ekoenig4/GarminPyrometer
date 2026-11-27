@echo off
rem Runs build -> deploy -> eject in order and stops at the first step that
rem fails, returning that step's exit code. Afterwards unplug the Montana,
rem test, plug it back in and run getlogs.bat.
rem Usage: ship.bat [drive letter, e.g. E]  (passed to deploy and eject;
rem        overrides MONTANA_DRIVE in those scripts)

setlocal
set "HERE=%~dp0"

echo === 1/3 build ===
call "%HERE%build.bat"
if errorlevel 1 goto :failed_build

echo.
echo === 2/3 deploy ===
call "%HERE%deploy.bat" %1
if errorlevel 1 goto :failed_deploy

echo.
echo === 3/3 eject ===
call "%HERE%eject.bat" %1
if errorlevel 1 goto :failed_eject

echo.
echo ALL DONE: built, deployed and ejected. Unplug the Montana and test.
exit /b 0

:failed_build
set "RC=%ERRORLEVEL%"
echo.
echo STOPPED: build failed. Nothing was deployed.
exit /b %RC%

:failed_deploy
set "RC=%ERRORLEVEL%"
echo.
echo STOPPED: deploy failed. The Montana was not ejected.
exit /b %RC%

:failed_eject
set "RC=%ERRORLEVEL%"
echo.
echo STOPPED: eject failed. The app was deployed; eject the Montana by hand.
exit /b %RC%
