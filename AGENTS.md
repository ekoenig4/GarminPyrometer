# AGENTS.md

Working notes for anyone (human or AI agent) developing this project. User-facing
behaviour, display states and the Ruuvi format are documented in
[README.md](README.md); this file covers how the code is organised, how to build
and debug it, and the hard-won constraints. Update it when you change any of
those.

## What this is

Garmin Connect IQ **data field** for the Montana 700 (`montana7xx`, CIQ API
3.2.0+, Monkey C). It passively scans BLE advertisements from Ruuvi sensors
(data format 5), shows up to 8 sensors side by side, and logs each displayed
sensor's temperature to the activity FIT file. Nothing is paired or connected.

## Code map

| File | Responsibility | Key entry points |
| --- | --- | --- |
| `source/RuuviSensorApp.mc` | `AppBase`. Two modes: data field (`getInitialView`) and settings menu (`getSettingsView`). Starts BLE 3 s after the view is created. Global helpers `trace()`, `vtrace()`, `memText()`, `getApp()`, `VERBOSE`. | `ensureScanner()`, `startScanner()`, `applySettings()`, `onStop()` |
| `source/RuuviSensorView.mc` | `DataField`. Per-second `compute()`, drawing, FIT logging. | `compute()`, `onUpdate()`, `setupFitFields()`, `logTemperatures()`, `claimFitSlots()`, `draw()` (layout from the `Layout` property), `fitValue()`, `formatReading()` |
| `source/RuuviScanner.mc` | `BleDelegate`. Scan control, Ruuvi format 5 decode, nearby-tag list, scan watchdog (`RuuviWatchdog` module). | `tick()`, `onScanResults()`, `decodeRuuvi()`, `restartScan()`, `getReading()`, `getStatus()` |
| `source/RuuviSettings.mc` | On-device Menu2 settings (sensor list, Display, units). Never touches BLE. | `RuuviMainMenu`, `RuuviMainMenuDelegate` |
| `source/RuuviConfig.mc` | `RuuviConfig` module: sensor-list storage, units, helpers. Sensor rows are `[mac, name, show, visible]` (`F_MAC`, `F_NAME`, `F_SHOW`, `F_VISIBLE`). `MAX_DEVICES = 8`. | `loadDevices()`, `saveDevices()`, `findDevice()`, `visibleIndices()`, `claimSlots()` |
| `source/test/*.mc` | `(:test)` unit tests for config helpers and the watchdog policy. | |
| `resources/fit/fit.xml` | FIT field descriptions; field ids 0-7 must match the ids passed to `createField()`. | |

Data flow: `view.compute()` (1 Hz) -> `scanner.tick()` housekeeping ->
`scanner.getReading(mac)` -> cells for `onUpdate()` and `logTemperatures()`.
Readings are `[tempC, humidity, hPa, timerMs]`.

## Build, deploy, debug workflow

Windows only. Scripts live in `scripts/`; each takes an optional drive letter
and has a `MONTANA_DRIVE` constant at the top (set to `D`).

```
scripts\build.bat     compile to bin\RuuviSensor.prg (log: bin\log.zip)
scripts\deploy.bat    copy the .prg to <drive>:\GARMIN\Apps\
scripts\eject.bat     eject all Garmin volumes (flash + SD card), via eject.ps1
   unplug, turn the Montana on, test, plug it back in
scripts\getlogs.bat   copy all of GARMIN\Apps\LOGS (app logs + CIQ_LOG.YML/.BAK crash logs)
                      to logs\<timestamp>\ and logs\latest\
```

```
scripts\getall.bat    run getlogs.bat then getfit.bat (both always run)
scripts\getfit.bat    copy GARMIN\Activities\*.fit to logs\fit\, then run checkfit.py
python scripts\checkfit.py [file.fit]   list the developer (sensor) fields in a
                      FIT file and whether they hold valid values; exit 0 = OK
```

`checkfit.py` needs `garmin-fit-sdk` (`getfit.bat` installs it with pip). It
reads developer fields from `record["developer_fields"]`, keyed by the index of
the field description; FIT's invalid float arrives as NaN. Decode with a fresh
`Stream` after `check_integrity()`, which consumes the stream.

`deploy.bat` also creates `LOGS\GarminPyrometer.TXT` if missing (see "Reading
the log") and **empties** it (and deletes `GarminPyrometer.BAK`) on every
deploy so a run's startup lines are not lost to log rollover. Run `getall.bat` before deploying if the old logs
matter. The crash logs `CIQ_LOG.*` are kept.

- `build.bat` has hard-coded absolute paths (JDK, SDK 9.2.0, developer key at
  `..\developer_key`). Fix them there if the machine changes.
- **`build.bat` targets `montana7xx_sim`** (the simulator target) and that file
  is what `deploy.bat` copies to the device. Whether this is right for the
  physical device is unverified; if the device behaves oddly, try
  `-d montana7xx`.
- `logs/`, `bin/`, `*.prg`, `*.der` are git-ignored.
- The Montana mounts as two volumes: internal flash (has `GARMIN\Apps`) and
  the SD card. Ejecting only one leaves it stuck in USB mode.
- In Git Bash a `.bat` does not run by name; use PowerShell/cmd, or
  `cmd //c`. The Bash tool here cannot find `monkeyc`, so go through
  `scripts\build.bat`.
- Unit tests: see README "Unit tests" (`--unit-test`, run `monkeydo` from
  PowerShell or cmd, not Git Bash).

**Dev loop rule:** end (discard) the activity on the Montana, or restart it,
before each deploy/test run. A start of the data field in an activity that
already has FIT fields from an earlier instance crashes in `createField`
(`IQ!` icon, no recovery until the activity ends); seen three times on
2026-11-27, always at the first field.

## Reading the log

The device writes `System.println` output to `GARMIN\Apps\LOGS\<app name>.TXT`
**only if that file already exists**. `<app name>` is the name the app is
installed under on the device, **not necessarily the project name**: the
installed app here is `GarminPyrometer` (see `Filename:` in `CIQ_LOG.YML` and
`DATA\GarminPyrometer.*`), so the log is `GarminPyrometer.TXT`. An empty
`RuuviSensor.txt` alone produced no output (found 2026-11-27), so it is no
longer created. The Montana also keeps `CIQ_LOG.YML` / `.BAK` there, which
record crashes (entries with no `Details`/`Stack` are not attributable;
`Failed invoking <symbol>` at `setupFitFields` were the FIT field-name crashes
already fixed). The files are small, so output must stay rate-limited.
Installed `.prg` files are consumed from `GARMIN\Apps` once the device is
unplugged.

- `trace(msg)` -> `RuuviSensor <ms>: msg` : always on. Lifecycle, scan state,
  restarts, 60 s scan summary and a 60 s `FIT status:` line (setup outcome of
  `setupFitFields`, field count, fields with a value, `setData` errors) so the
  reason for missing FIT logging survives log rollover.
- `vtrace(msg)` -> `RuuviSensor V <ms>: msg` : verbose, gated by
  `const VERBOSE` in `RuuviSensorApp.mc`. Covers device/firmware/memory at
  start, every scan-state request, the sensor list on change, per-tag adverts
  (max one per 60 s per tag), unlisted tags (once each), a 60 s stats block
  incl. free memory and per-reading ages, FIT field creation (a line *before*
  each `createField`, so a fatal crash is traceable), and a 120 s FIT slot
  snapshot (mac / listed / visible / reading / logged-or-invalid; empty slots
  are only counted in the header line). The log file is small and rolls over,
  so keep the periodic output sparse or the startup lines are lost.
- Errors print a stack trace (`e.printStackTrace()`).
- Add new diagnostics with `vtrace` and rate-limit them; use `memText()` for
  memory.

## Constraints and gotchas (do not relearn these)

- **No `Timer` in data fields.** Periodic work runs from `scanner.tick()`,
  called by `compute()` once a second.
- **Never use BLE in settings mode.** It caused a System Error when the menu
  closed on the Montana. The settings menu reads the nearby-tag list the
  scanner published to `Application.Storage` (`NEARBY_KEY`).
- **BLE starts 3 s after the view is created** (`BLE_START_DELAY_MS`) so the
  previous instance's BLE state is cleaned up. `onStop()` must null the
  scanner so a later `getInitialView()` starts a fresh one.
- **FIT fields are created once, in the view constructor, for all 8 slots**,
  never during the activity (the list is usually filled in while the field is
  already running). `createField()` can fail fatally (CIQ 6.0.2 on Montana),
  which `try/catch` cannot stop: a `fitGuard2` Storage marker records the slot
  being created and a remembered `fitLimit2` caps later starts. A crash on
  slot 0 is never saved as a limit (found 2026-11-27: a saved limit of 0 from
  an old, since-fixed name crash disabled FIT logging for good, "0 FIT fields"
  in the log), so such a start just runs without fields and the next retries.
  The `2` suffix reset the stale values once; bump it again if a bad value
  ever has to be dropped. FIT field names
  must be printable ASCII, <= 16 bytes (`fitFieldName()`). Slots are claimed by
  MAC and never reassigned mid-activity (`claimFitSlots()`).
- **FIT invalid value** is a float with bits `0xFFFFFFFF`
  (`mFitInvalid`), written whenever a sensor is hidden, removed or silent
  for 60 s.
- **Watchdog:** per *displayed* sensor (`mSearchStart` / `mFails` in the
  scanner, keyed by MAC, kept in step with the list by `syncShown()`); hidden
  sensors are never retried. One scan serves all sensors, so any stalled
  displayed sensor can request a restart after 45 s of silence (Ruuvi tags may advertise only every 20-30 s; 6 s caused 140+ restarts in 30 min), with its own
  back-off of 30 s / 60 s (`RuuviWatchdog`). A restart only counts a
  failed retry for sensors that are silent. Display text comes from
  `getSearchText(mac)` (`SEARCHING` / `NOT FOUND`). Stale marker `?` after
  30 s and FIT gap after 60 s.
- **Rendering:** `onUpdate()` must never throw (an uncaught error replaces the
  field with the app icon), so it and `compute()` are wrapped in try/catch.
- **Compiler quirk:** monkeyc 9.2 can abort with "Redefinition of label" for
  two punctuation-only string literals with the same hash (e.g. `", "` and
  `"+?"`). Avoid punctuation-only literals.
- **Tag name** is usually not received (scan response); the fallback label is
  `Ruuvi XXXX` (last 4 MAC hex digits).
- **Settings change restarts the data field (found 2026-11-27 from a device
  log):** confirming a settings change makes the device stop the settings
  instance (`onStop`, settings mode true) and, some seconds later, start a
  *new* app instance (`getInitialView`). Creating the FIT fields again in that
  instance failed fatally in `createField` ("Failed invoking <symbol>",
  `CIQ_LOG.YML`), leaving the "IQ!" icon. The inferred cause is that the
  activity already has those fields from the first instance (not proven).
  Fix: `onStop` stores `settingsClosedAt`; `restartedAfterSettings()` in the
  view skips FIT field creation for a start within 180 s of it, or while the
  activity timer is running/paused, so the field keeps displaying but has **no
  FIT logging until the next start**. Whether the old instance's fields keep
  recording is unknown. Re-test this on the device; if logging must survive a
  settings change, try creating the fields under new ids instead.
  **Experiment (2026-11-27, untested):** skipping on "settings closed < 180 s
  ago" alone left a whole 53 s activity without FIT logging (the restart
  happened before the activity started, timer state 0, so nothing was logged).
  Now only a running/paused timer skips the fields; a restart after settings
  with the timer stopped creates them. Check the next log for
  `start N s after the settings menu closed, creating FIT fields anyway`
  followed by `view created, 8 FIT fields` (works) or a `Failed invoking`
  crash at `setupFitFields` in `CIQ_LOG.YML` (does not; revert to skipping).
- In the simulator use Settings -> Trigger App Settings to open the menu
  (and Timeout App Settings before triggering it again).

## Conventions

- Keep doc comments (`//!`) on every function and constants; match the
  existing style.
- Typed signatures (`as Number`, `as Array<Array>`) throughout.
- Persistent data goes through `Application.Storage` (sensor list under
  `DEVICES_KEY`); units are properties (`TempUnit`, `PressureUnit`).
- When adding a setting: `properties.xml` + `settings.xml` + `strings.xml`
  (Garmin Connect) and the matching menu entry in `RuuviSettings.mc`.
- When adding a FIT field: update `resources/fit/fit.xml` and the id range in
  `setupFitFields()`.

## Open items

- Confirm the correct build target for the physical Montana (see above).
- Review the first verbose log from a real run; tune `SNAPSHOT_MS`,
  `ADVERT_LOG_MS` and the 30 s stats interval if the file fills up.
- Verbose logging has been compiled successfully but not yet reviewed on the
  device.
