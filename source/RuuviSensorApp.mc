//
// RuuviSensorApp.mc
//
// Application entry point for the RuuviSensor data field.
//
//   * Data field mode (getInitialView()): BLE is started a few seconds after
//     the field starts (see ensureScanner()) and the scanner decodes Ruuvi
//     broadcasts for the sensors in the list.
//   * Settings mode (getSettingsView()): the on-device menu edits the sensor
//     list and units. It never touches BLE: on the Montana, BLE activity in
//     that context caused a System Error when the menu closed.
//
import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;
using Toybox.BluetoothLowEnergy as Ble;

class RuuviSensorApp extends Application.AppBase {

    // BLE is started this long after the data field view is created, so the
    // previous instance's BLE state has been cleaned up first.
    private const BLE_START_DELAY_MS = 3000;

    // Scanner; created in data field mode only.
    private var mScanner as RuuviScanner?;

    // System.getTimer() when getInitialView() ran (0 = not in data field mode).
    private var mViewStartMs as Number = 0;

    // true once getSettingsView() ran: this instance hosts the settings menu.
    private var mSettingsMode as Boolean = false;

    // System.getTimer() when this instance was created; identifies the
    // instance in the lifecycle log.
    private var mCreatedMs as Number;

    // Display units, cached from the settings (see loadUnits()).
    private var mFahrenheit as Boolean = false;
    private var mPressureUnit as Number = 0;   // RuuviConfig.PRESSURE_*
    private var mLayout as Number = 0;         // RuuviConfig.LAYOUT_*

    //! Constructor.
    function initialize() {
        AppBase.initialize();
        mCreatedMs = System.getTimer();
        trace("new app instance " + mCreatedMs);
        try {
            var ds = System.getDeviceSettings();
            var fw = ds.firmwareVersion;
            var mv = ds.monkeyVersion;
            vtrace("device " + ds.partNumber
                + " firmware " + ((fw != null && fw.size() >= 2) ? (fw[0] + "." + fw[1]) : "?")
                + " monkey " + ((mv != null && mv.size() >= 3) ? (mv[0] + "." + mv[1] + "." + mv[2]) : "?")
                + ", " + memText());
        } catch (e) {
            vtrace("device info unavailable: " + e.getErrorMessage());
        }
    }

    //! Called when the app starts (data field or settings menu).
    //! @param state Startup arguments (unused)
    function onStart(state as Dictionary?) as Void {
        trace("onStart, instance " + mCreatedMs);
    }

    //! Called when the data field is removed or the activity ends, and when
    //! the settings menu closes. Stops BLE and forgets the scanner and start
    //! time, so a later getInitialView() on this same instance starts BLE
    //! afresh instead of keeping a scanner that has been shut down for good.
    //! @param state Shutdown arguments (unused)
    function onStop(state as Dictionary?) as Void {
        trace("onStop, instance " + mCreatedMs + ", settings mode " + mSettingsMode);
        if (mSettingsMode) {
            // The device restarts the data field (a new instance) after the
            // settings menu closes; note when, so that instance does not try
            // to create FIT fields again (see RuuviSensorView).
            try {
                Application.Storage.setValue(SETTINGS_CLOSED_KEY, Time.now().value());
            } catch (e) {
            }
        }
        var scanner = mScanner;
        mScanner = null;
        mViewStartMs = 0;
        if (scanner != null) {
            scanner.shutdown();
        }
    }

    //! Returns the data field view.
    //! @return Array containing the RuuviSensorView
    function getInitialView() {
        trace("getInitialView, instance " + mCreatedMs);
        mViewStartMs = System.getTimer();
        loadUnits();
        return [new RuuviSensorView()];
    }

    //! Returns the on-device settings menu (sensor list and units). On the
    //! device it is reached from the Connect IQ data field menu.
    //! @return [Menu2, Menu2InputDelegate]
    function getSettingsView() {
        trace("getSettingsView, instance " + mCreatedMs);
        mSettingsMode = true;
        return [new RuuviMainMenu(), new RuuviMainMenuDelegate()];
    }

    //! Called when settings are changed from Garmin Connect (store installs).
    function onSettingsChanged() as Void {
        trace("onSettingsChanged, instance " + mCreatedMs);
        applySettings();
    }

    //! Re-reads units and the sensor list.
    function applySettings() as Void {
        vtrace("applySettings begin, instance " + mCreatedMs + ", scanner "
            + (mScanner != null) + ", settings mode " + mSettingsMode + ", " + memText());
        try {
            loadUnits();
            var scanner = mScanner;
            if (scanner != null) {
                scanner.reloadDevices();
            }
            WatchUi.requestUpdate();
        } catch (e) {
            System.println("RuuviSensor: applySettings error: " + e.getErrorMessage());
            e.printStackTrace();
        }
        vtrace("applySettings done");
    }

    //! Returns the scanner, starting BLE once BLE_START_DELAY_MS has passed
    //! since the data field view was created. Called by the view on every
    //! compute().
    //! @return Scanner, or null while waiting / when BLE is unsupported
    function ensureScanner() as RuuviScanner? {
        if (mScanner == null && mViewStartMs != 0
                && (System.getTimer() - mViewStartMs) >= BLE_START_DELAY_MS) {
            startScanner();
        }
        return mScanner;
    }

    //! @return true if this product supports Connect IQ BLE
    function hasBle() as Boolean {
        return (Toybox has :BluetoothLowEnergy);
    }

    //! @return true to show temperatures in °F
    function useFahrenheit() as Boolean {
        return mFahrenheit;
    }

    //! @return Pressure unit (RuuviConfig.PRESSURE_*)
    function getPressureUnit() as Number {
        return mPressureUnit;
    }

    //! @return How the sensors are arranged (RuuviConfig.LAYOUT_*)
    function getLayout() as Number {
        return mLayout;
    }

    //! Creates the scanner, registers it and starts scanning. Idempotent.
    private function startScanner() as Void {
        if (mScanner != null || !hasBle()) {
            return;
        }
        try {
            vtrace("starting scanner, " + memText());
            var scanner = new RuuviScanner();
            Ble.setDelegate(scanner);
            mScanner = scanner;
            scanner.start();
            vtrace("scanner started, " + memText());
        } catch (e) {
            System.println("RuuviSensor: BLE start failed: " + e.getErrorMessage());
            e.printStackTrace();
        }
    }

    //! Caches the display units so compute() does not read properties every
    //! second.
    private function loadUnits() as Void {
        mFahrenheit = RuuviConfig.useFahrenheit();
        mPressureUnit = RuuviConfig.getNumber(RuuviConfig.PRESSURE_UNIT_KEY, RuuviConfig.PRESSURE_HPA);
        mLayout = RuuviConfig.getNumber(RuuviConfig.LAYOUT_KEY, RuuviConfig.LAYOUT_SIDE_BY_SIDE);
    }
}

//! Writes a lifecycle line to the log (GARMIN/APPS/LOGS/RUUVISENSOR.TXT on
//! the device, the console in the simulator), stamped with System.getTimer()
//! so the order of events across app instances can be followed.
//! @param msg Message
function trace(msg as String) as Void {
    System.println("RuuviSensor " + System.getTimer() + " " + clockText() + ": " + msg);
}

//! @return Local wall-clock time hh:mm:ss, to line log lines up with the
//!         crash log (CIQ_LOG.YML, UTC) and with what was done on the device
function clockText() as String {
    var c = System.getClockTime();
    return c.hour.format("%02d") + ":" + c.min.format("%02d") + ":" + c.sec.format("%02d");
}

//! Storage key: epoch seconds when the settings menu instance last stopped.
const SETTINGS_CLOSED_KEY = "settingsClosedAt";

//! Set to false to silence the verbose diagnostics (vtrace) in the log.
const VERBOSE = true;

//! Verbose diagnostic line, written like trace() but prefixed "V" and only
//! when VERBOSE is on. Callers must rate-limit: the device log file is small.
//! @param msg Message
function vtrace(msg as String) as Void {
    if (VERBOSE) {
        System.println("RuuviSensor V " + System.getTimer() + " " + clockText() + ": " + msg);
    }
}

//! @return Free memory and used memory in bytes, as text for the log
function memText() as String {
    var s = System.getSystemStats();
    return "mem free " + s.freeMemory + " used " + s.usedMemory;
}

//! Returns the running application instance.
function getApp() as RuuviSensorApp {
    return Application.getApp() as RuuviSensorApp;
}
