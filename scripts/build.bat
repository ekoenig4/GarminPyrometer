@echo off
rem Compiles the RuuviSensor project for the Montana simulator target.
rem Output: bin\RuuviSensor.prg (compiler debug log: bin\log.zip).
rem Exit code is the compiler's, so it can be used from scripts.

setlocal

set "JAVA=C:\Program Files\Java\jdk-27\bin\java.exe"
set "SDK=c:\Users\evank\AppData\Roaming\Garmin\ConnectIQ\Sdks\connectiq-sdk-win-9.2.0-2026-06-09-92a1605b2"
set "PROJECT=c:\Users\evank\Documents\GarminApp\RuuviSensor"
set "KEY=c:\Users\evank\Documents\GarminApp\developer_key"

cd /d "%PROJECT%" || exit /b 1
if not exist bin mkdir bin

"%JAVA%" -Xms1g -Dfile.encoding=UTF-8 -Dapple.awt.UIElement=true ^
  -jar "%SDK%\bin\monkeybrains.jar" ^
  -o bin\RuuviSensor.prg ^
  -f "%PROJECT%\monkey.jungle" ^
  -y "%KEY%" ^
  -d montana7xx_sim ^
  -w ^
  --debug-log-level 3 ^
  --debug-log-output "%PROJECT%\bin\log.zip"

set "RC=%ERRORLEVEL%"
if %RC% neq 0 (
    echo BUILD FAILED, exit code %RC%
) else (
    echo BUILD OK: bin\RuuviSensor.prg
)
exit /b %RC%
