//
// RuuviSensorView.mc
//
// Data field showing the sensors in the RuuviSensor list side by side. Each
// visible sensor (chosen under Display in the settings menu) gets a cell
// with its name as the header and the quantity chosen in its "Show" setting
// as the value:
//
//     +------------+------------+------------+
//     | Balloon 1  | Balloon 2  | Burner     |
//     |  23.5 °C   |   61 %RH   |  SCAN 3 found
//     +------------+------------+------------+
//
//     23.5 °C               Show = Temperature (the default)
//     T:23.5 H:61 P:1013    Show = All
//     SEARCHING             not heard yet, scan just (re)started
//     NOT FOUND             not heard after the search window; the scan is
//                           restarted and searches again (also after no
//                           broadcast for 60 s)
//
// The cells are laid out side by side (one row) or stacked (one column),
// as chosen in the settings; the arrangement never changes with the number of
// sensors. The field is drawn by hand
// (DataField + onUpdate) so single readings use the device's number fonts
// with the unit in a smaller font beside them, like the native fields.
//
// The temperature of every displayed sensor is also written to the
// activity's FIT file (see setupFitFields() and logTemperatures()).
//
import Toybox.Activity;
import Toybox.Application;
import Toybox.FitContributor;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

class RuuviSensorView extends WatchUi.DataField {

    // Readings older than this are flagged with "?" (tag went quiet)...
    private const STALE_DATA_MS = 30000;
    // ...and older than this are replaced by "---" (and not logged).
    private const LOST_DATA_MS = 60000;

    // Header when the list is empty.
    private const APP_LABEL = "RuuviSensor";

    // A start this soon after the settings menu stopped is the restart that
    // follows a settings change (the device started it 18 s later in a test).
    private const RESTART_WINDOW_S = 180;

    // Storage key of the "FIT field creation in progress" marker.
    private const FIT_GUARD_KEY = "fitGuard2";
    // Storage key of the number of FIT fields known to be creatable.
    private const FIT_LIMIT_KEY = "fitLimit2";

    // Value fonts, largest first. Number fonts only contain digits and a few
    // symbols, so they are used for plain numbers only. FONT_NUMBER_THAI_HOT
    // is left out: on the Montana it dwarfs the native fields.
    private const NUMBER_FONTS = [
        Graphics.FONT_NUMBER_HOT,
        Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD,
        Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL,
        Graphics.FONT_TINY, Graphics.FONT_XTINY
    ];
    private const TEXT_FONTS = [
        Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL,
        Graphics.FONT_TINY, Graphics.FONT_XTINY
    ];

    // A cell is [label, value, unit, numeric]: header, main value, unit drawn
    // after a numeric value, and whether the value is a plain number.
    private const C_LABEL = 0;
    private const C_VALUE = 1;
    private const C_UNIT = 2;
    private const C_NUMERIC = 3;

    // What onUpdate() draws, prepared by compute(): one cell per visible
    // sensor, or a single status cell.
    private var mCells as Array<Array>;

    // FIT temperature fields (id = slot 0..MAX_DEVICES-1) and the MAC each
    // logs (null = slot not claimed by a sensor yet).
    private var mFitFields as Array<FitContributor.Field>;
    private var mFitMacs as Array<String?>;

    // Verbose: log the first compute() / onUpdate() after each onShow().
    private var mLogNextCompute as Boolean = false;
    private var mLogNextDraw as Boolean = false;
    private var mComputeCount as Number = 0;

    // Verbose snapshot of the FIT slots every SNAPSHOT_MS (long enough that
    // the app's startup lines are not rolled out of the small log file).
    private const SNAPSHOT_MS = 120000;
    private var mLastSnapMs as Number = 0;

    // Float with the bit pattern 0xFFFFFFFF, FIT's "invalid" float32 value:
    // logged while a sensor has no reading.
    private var mFitInvalid as Float;

    // Outcome of setupFitFields(), repeated in the always-on FIT status line
    // (FIT_STATUS_MS) so it survives log rollover on long activities.
    private var mFitSetup as String = "not run";
    private var mFitErrors as Number = 0;       // setData() failures
    private var mFitLastError as String = "";
    private var mLastFitStatusMs as Number = 0;
    private const FIT_STATUS_MS = 60000;

    //! Constructor. Creates the FIT fields (one per possible sensor).
    function initialize() {
        DataField.initialize();
        mCells = [statusCell(APP_LABEL, "")] as Array<Array>;
        mFitFields = [] as Array<FitContributor.Field>;
        mFitMacs = [] as Array<String?>;
        mFitInvalid = [0xFF, 0xFF, 0xFF, 0xFF]b.decodeNumber(Lang.NUMBER_FORMAT_FLOAT, {}) as Float;
        setupFitFields(RuuviConfig.loadDevices());
        trace("view created, " + mFitFields.size() + " FIT fields");
    }

    //! The field is shown (also when the settings menu above it closes).
    function onShow() as Void {
        trace("view onShow");
        mLogNextCompute = true;
        mLogNextDraw = true;
    }

    //! The field is hidden (also when the settings menu opens above it).
    function onHide() as Void {
        trace("view onHide");
    }

    //! Called once per second by the activity. Drives the scanner, logs the
    //! temperatures and prepares a cell for each visible sensor.
    //! @param info Activity info (unused; data comes from BLE)
    function compute(info as Activity.Info) as Void {
        if (mLogNextCompute) {
            mLogNextCompute = false;
            vtrace("first compute after onShow");
        }
        // Heartbeat: every 3 s for the first minute of this instance, to see
        // exactly when it stops running (e.g. after a settings restart).
        mComputeCount++;
        if (mComputeCount <= 60 && (mComputeCount % 3) == 0) {
            vtrace("alive, compute #" + mComputeCount);
        }
        // BLE starts a few seconds after the field does (see RuuviSensorApp).
        var app = getApp();
        var scanner = app.ensureScanner();
        if (scanner == null) {
            mCells = [statusCell(APP_LABEL, app.hasBle() ? "STARTING" : "NO BLE")] as Array<Array>;
            return;
        }

        try {
            scanner.tick();
            var now = System.getTimer();
            logTemperatures(scanner, now);

            var devices = scanner.getDevices();
            if (devices.size() == 0) {
                // Still scanning, so the settings menu can offer nearby tags.
                mCells = [statusCell(APP_LABEL, "NO SENSORS " + scanner.getStatus())] as Array<Array>;
                return;
            }
            var shown = RuuviConfig.visibleIndices(devices);
            if (shown.size() == 0) {
                mCells = [statusCell(APP_LABEL, "NONE SHOWN")] as Array<Array>;
                return;
            }

            var cells = [] as Array<Array>;
            for (var i = 0; i < shown.size(); i++) {
                var dev = devices[shown[i]];
                var mac = dev[RuuviConfig.F_MAC] as String;
                var cell = formatReading(mac, scanner.getReading(mac), dev[RuuviConfig.F_SHOW] as Number,
                    scanner, now);
                cell[C_LABEL] = dev[RuuviConfig.F_NAME] as String;
                cells.add(cell);
            }
            mCells = cells;
        } catch (e) {
            // Never let a display problem crash the data field.
            System.println("RuuviSensor: compute error: " + e.getErrorMessage());
            e.printStackTrace();
            mCells = [statusCell(APP_LABEL, "---")] as Array<Array>;
        }
    }

    //! Draws the cells in the grid that fits them best, in the device's data
    //! field colours.
    //! @param dc Device context
    function onUpdate(dc as Graphics.Dc) as Void {
        if (mLogNextDraw) {
            mLogNextDraw = false;
            vtrace("first onUpdate after onShow, " + dc.getWidth() + "x" + dc.getHeight());
        }
        try {
            draw(dc);
        } catch (e) {
            // An uncaught error here ends the data field (it then shows the
            // app icon); log it and leave this frame blank instead.
            System.println("RuuviSensor: draw error: " + e.getErrorMessage());
            e.printStackTrace();
        }
    }

    // ---------------------------------------------------------------------
    // FIT logging
    // ---------------------------------------------------------------------

    //! Creates MAX_DEVICES FIT temperature fields (°C, record level) once
    //! when the field starts: fields are only created here, as in Garmin's
    //! samples, never during the activity. All slots are created even when
    //! fewer sensors are listed, because the list is usually filled from the
    //! settings menu while this field is already running (the view is not
    //! recreated when the menu closes); with one field per listed sensor
    //! those sensors were displayed but never logged. Slot i starts out
    //! claimed by the sensor at list position i, named after it; empty slots
    //! are named "sensor N" and claimed by sensors added later (see
    //! claimFitSlots()). The field id matches the fitField entries in
    //! resources/fit/fit.xml. Which fields get values is decided by
    //! logTemperatures().
    //! @param devices Sensor list
    private function setupFitFields(devices as Array<Array>) as Void {
        // createField() can fail with a fatal error that try/catch cannot
        // stop (seen on the Montana, CIQ 6.0.2), leaving only the app icon.
        // Leave a marker before each slot and remove it afterwards.
        // The marker holds the slot being created; if it is still there, the
        // last start died on that slot, so only the slots before it are
        // created from now on (the limit is remembered across starts).
        if (restartedAfterSettings()) {
            // The activity is running or paused and already has these
            // fields; creating them again crashed the app ("IQ!" icon, fatal
            // "Failed invoking <symbol>" in createField, seen on the Montana).
            // The field keeps displaying; FIT logging resumes at the next start.
            trace("activity already running: FIT fields not created, no FIT logging until the next start");
            mFitSetup = "SKIPPED (activity timer already running or paused)";
            try {
                // A crash marker left by an earlier failed restart would
                // make the next normal start skip its fields.
                Application.Storage.deleteValue(FIT_GUARD_KEY);
            } catch (e) {
            }
            return;
        }
        var limit = RuuviConfig.MAX_DEVICES;
        try {
            // Keys of older builds: a "limit 0" saved by a crash that has
            // since been fixed kept every later start from creating any FIT
            // field (nothing was logged). The new keys start clean.
            Application.Storage.deleteValue("fitGuard");
            Application.Storage.deleteValue("fitLimit");
        } catch (e) {
        }
        vtrace("setupFitFields: " + devices.size() + " listed, max " + limit + ", guard "
            + Application.Storage.getValue(FIT_GUARD_KEY) + ", saved limit "
            + Application.Storage.getValue(FIT_LIMIT_KEY));
        try {
            var tried = Application.Storage.getValue(FIT_GUARD_KEY);
            var saved = Application.Storage.getValue(FIT_LIMIT_KEY);
            // A saved limit below 1 is never trusted (see below).
            if (saved instanceof Number && saved >= 1 && saved < limit) {
                limit = saved;
            }
            if (tried instanceof Number && tried < limit) {
                limit = tried;
                if (limit >= 1) {
                    Application.Storage.setValue(FIT_LIMIT_KEY, limit);
                }
                // A crash on slot 0 is not remembered: that would switch FIT
                // logging off for good. This start runs without fields and
                // the next one tries again.
                System.println("RuuviSensor: FIT field " + tried + " crashed last time, limit " + limit);
                mFitSetup = "limit " + limit + " (slot " + tried + " crashed last time)";
            }
        } catch (e) {
        }
        if (mFitSetup.equals("not run")) {
            mFitSetup = "";
        }
        for (var i = 0; i < limit; i++) {
            var listed = i < devices.size();
            vtrace("creating FIT field " + i + " of " + limit + ", " + memText());
            try {
                Application.Storage.setValue(FIT_GUARD_KEY, i);
            } catch (e) {
            }
            try {
                var name = listed ? (devices[i][RuuviConfig.F_NAME] as String) : "";
                var field = createField(fitFieldName(name, i), i,
                    FitContributor.DATA_TYPE_FLOAT,
                    { :mesgType => FitContributor.MESG_TYPE_RECORD, :units => "C" });
                // Track the field before touching it: it exists in the FIT file
                // from here on, so a failing setData() must not hide it.
                mFitFields.add(field);
                mFitMacs.add(listed ? (devices[i][RuuviConfig.F_MAC] as String) : null);
                field.setData(mFitInvalid);
                vtrace("FIT field " + i + " created '" + fitFieldName(name, i) + "' for "
                    + (listed ? devices[i][RuuviConfig.F_MAC] : "(empty slot)"));
            } catch (e) {
                mFitSetup += " ERROR slot " + i + ": " + e.getErrorMessage() + ";";
                System.println("RuuviSensor: cannot create FIT field " + i + ": " + e.getErrorMessage());
                e.printStackTrace();
            }
        }
        try {
            Application.Storage.deleteValue(FIT_GUARD_KEY);
        } catch (e) {
        }
        mFitSetup = "created " + mFitFields.size() + " of " + limit + " fields" + (mFitSetup.length() > 0 ? ", " + mFitSetup : "");
    }

    //! Whether this instance is the restart of the data field that follows a
    //! settings change while an activity is already running or paused (the
    //! activity then already has these fields). A start soon after the
    //! settings menu closed with no activity running (timer stopped) now
    //! creates the fields (experiment, see below). The stop time is consumed,
    //! so it is noted for one start only.
    //! @return true if FIT fields must not be created
    private function restartedAfterSettings() as Boolean {
        var skip = false;
        var reason = "";
        try {
            var closedAt = Application.Storage.getValue(SETTINGS_CLOSED_KEY);
            Application.Storage.deleteValue(SETTINGS_CLOSED_KEY);
            if (closedAt instanceof Number) {
                var age = Time.now().value() - closedAt;
                vtrace("settings menu closed " + age + " s ago");
                // EXPERIMENT: a start right after the settings menu closed no
                // longer skips the fields by itself (it used to, which left
                // the whole activity without FIT logging). Only noted in the
                // log; if createField crashes, the guard/limit recovers.
                if (age >= 0 && age <= RESTART_WINDOW_S) {
                    trace("start " + age + " s after the settings menu closed, creating FIT fields anyway");
                }
            }
        } catch (e) {
        }
        try {
            var info = Activity.getActivityInfo();
            var state = (info != null) ? info.timerState : null;
            // Always printed (not vtrace): this decides whether anything is
            // logged to the FIT file.
            trace("activity timer state " + state);
            if (state == Activity.TIMER_STATE_ON || state == Activity.TIMER_STATE_PAUSED) {
                skip = true;
                reason = (reason.length() > 0 ? reason + ", " : "") + "activity timer state " + state;
            }
        } catch (e) {
        }
        if (skip) {
            trace("FIT field creation skipped: " + reason);
        }
        return skip;
    }

    //! @param name  Sensor name
    //! @param index List position
    //! @return FIT field name: the sensor's name, at most 16 characters
    //!         ("sensor 1" etc. if the name is empty)
    private function fitFieldName(name as String, index as Number) as String {
        // createField() limits the name to 16 *bytes* and a bad name is a
        // fatal "Failed invoking <symbol>" that try/catch cannot stop, so keep
        // printable ASCII only (1 byte per character) and cut to 16.
        var out = "";
        var chars = name.toCharArray();
        for (var i = 0; i < chars.size() && out.length() < 16; i++) {
            var code = chars[i].toNumber();
            if (code >= 32 && code < 127) {
                out += chars[i].toString();
            }
        }
        out = out.length() > 0 ? out : ("sensor " + (index + 1));
        return out;
    }

    //! Logs the displayed sensors: each FIT field gets its sensor's latest
    //! temperature (°C), or FIT's invalid value (a gap) while the sensor is
    //! switched off under Display, removed, or not heard for LOST_DATA_MS.
    //! Switching a sensor on or off takes effect at once; a sensor added to
    //! the list during the activity is logged in the first free slot.
    //! @param scanner Scanner
    //! @param now     System.getTimer()
    private function logTemperatures(scanner as RuuviScanner, now as Number) as Void {
        var devices = scanner.getDevices();
        claimFitSlots(devices);
        var snap = VERBOSE && (now - mLastSnapMs) >= SNAPSHOT_MS;
        if (snap) {
            mLastSnapMs = now;
            var empty = 0;
            for (var j = 0; j < mFitMacs.size(); j++) {
                if (mFitMacs[j] == null) {
                    empty++;
                }
            }
            vtrace("fit snapshot (" + mFitFields.size() + " fields, " + empty + " empty), " + memText());
        }
        var loggedNow = 0;
        for (var i = 0; i < mFitFields.size(); i++) {
            var mac = mFitMacs[i];
            var idx = (mac != null) ? RuuviConfig.findDevice(devices, mac) : -1;
            var reading = (idx >= 0 && devices[idx][RuuviConfig.F_VISIBLE] == true)
                ? scanner.getReading(mac as String) : null;
            var logged = reading != null && (now - (reading[3] as Number)) <= LOST_DATA_MS;
            try {
                if (logged) {
                    mFitFields[i].setData(reading[0] as Float);
                    loggedNow++;
                } else {
                    mFitFields[i].setData(mFitInvalid);
                }
            } catch (e) {
                mFitErrors++;
                mFitLastError = "slot " + i + ": " + e.getErrorMessage();
            }
            // Empty slots are only counted in the snapshot header.
            if (snap && mac != null) {
                vtrace("  slot " + i + " mac " + mac + " listed " + (idx >= 0)
                    + " visible " + (idx >= 0 && devices[idx][RuuviConfig.F_VISIBLE] == true)
                    + " reading " + (reading == null ? "none"
                        : ("T " + (reading[0] as Float).format("%.2f") + " age "
                            + ((now - (reading[3] as Number)) / 1000) + " s"))
                    + " -> " + (logged ? "logged" : "invalid"));
            }
        }
        // Always on, one short line a minute: why there is (no) FIT logging.
        if ((now - mLastFitStatusMs) >= FIT_STATUS_MS) {
            mLastFitStatusMs = now;
            trace("FIT status: setup " + mFitSetup + "; " + mFitFields.size() + " fields, "
                + loggedNow + " with a value now, setData errors " + mFitErrors
                + (mFitErrors > 0 ? " (last " + mFitLastError + ")" : ""));
        }
    }

    //! Gives each listed sensor that has no FIT slot yet the first unclaimed
    //! slot. A slot keeps its sensor for the rest of the activity (also if
    //! the sensor is removed), so a field never switches sensors mid-file.
    //! @param devices Sensor list
    private function claimFitSlots(devices as Array<Array>) as Void {
        var claimed = RuuviConfig.claimSlots(mFitMacs, devices);
        for (var i = 0; i < claimed.size(); i++) {
            var slot = claimed[i];
            var idx = RuuviConfig.findDevice(devices, mFitMacs[slot] as String);
            trace("FIT slot " + (slot + 1) + " now logs " + devices[idx][RuuviConfig.F_NAME]);
        }
    }

    // ---------------------------------------------------------------------
    // Drawing
    // ---------------------------------------------------------------------

    //! Does the drawing for onUpdate(): picks the grid, then draws each cell
    //! and the lines between them.
    //! @param dc Device context
    private function draw(dc as Graphics.Dc) as Void {
        var bg = getBackgroundColor();
        var fg = (bg == Graphics.COLOR_BLACK) ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        dc.setColor(fg, bg);
        dc.clear();

        var w = dc.getWidth();
        var h = dc.getHeight();
        var cells = mCells;
        var n = cells.size();
        // The arrangement is a setting, never chosen from the cell sizes.
        var cols = (getApp().getLayout() == RuuviConfig.LAYOUT_STACKED) ? 1 : n;
        if (cols < 1) {
            cols = 1;
        }
        var rows = (n + cols - 1) / cols;

        for (var i = 0; i < n; i++) {
            var col = i % cols;
            var row = i / cols;
            // Integer edges so neighbouring cells share their border pixels.
            var x0 = col * w / cols;
            var x1 = (col + 1) * w / cols;
            var y0 = row * h / rows;
            var y1 = (row + 1) * h / rows;
            drawCell(dc, cells[i], x0, y0, x1 - x0, y1 - y0);
        }

        // Lines between the cells.
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        for (var c = 1; c < cols; c++) {
            var x = c * w / cols;
            dc.drawLine(x, 0, x, h);
        }
        for (var r = 1; r < rows; r++) {
            var y = r * h / rows;
            dc.drawLine(0, y, w, y);
        }
    }

    //! @param h Cell height
    //! @return Header font for a cell of this height (system fonts, as the
    //!         device's own data field labels use)
    private function labelFont(h as Number) as Graphics.FontType {
        return (h >= 120) ? Graphics.FONT_SYSTEM_MEDIUM
            : ((h >= 70) ? Graphics.FONT_SYSTEM_SMALL : Graphics.FONT_SYSTEM_TINY);
    }

    //! @param h Cell height
    //! @return Unit font for a cell of this height
    private function unitFont(h as Number) as Graphics.FontType {
        return (h >= 120) ? Graphics.FONT_LARGE
            : ((h >= 70) ? Graphics.FONT_MEDIUM : Graphics.FONT_SMALL);
    }

    //! Finds the largest value font that fits a cell below its header.
    //! @param dc   Device context
    //! @param cell Cell [label, value, unit, numeric]
    //! @param w    Cell width
    //! @param h    Cell height
    //! @return [font, fits]: fits is false if even the smallest font is too
    //!         big (the smallest font is returned then)
    private function fitValue(dc as Graphics.Dc, cell as Array, w as Number, h as Number) as Array {
        var avail = h - dc.getFontHeight(labelFont(h)) - 1;
        var maxW = w - 6;
        var value = cell[C_VALUE] as String;
        var unit = cell[C_UNIT] as String;
        var unitW = (unit.length() > 0) ? dc.getTextWidthInPixels(" " + unit, unitFont(h)) : 0;

        var fonts = (cell[C_NUMERIC] as Boolean) ? NUMBER_FONTS : TEXT_FONTS;
        for (var i = 0; i < fonts.size(); i++) {
            var f = fonts[i];
            // Fit the full line height so the number is not oversized.
            if (dc.getFontHeight(f) <= avail && dc.getTextWidthInPixels(value, f) + unitW <= maxW) {
                return [f, true];
            }
        }
        return [fonts[fonts.size() - 1], false];
    }

    //! Draws one cell: the header at the top and the value in the largest
    //! font that fits the space below it.
    //! @param dc   Device context
    //! @param cell Cell [label, value, unit, numeric]
    //! @param x0   Left edge
    //! @param y0   Top edge
    //! @param w    Width
    //! @param h    Height
    private function drawCell(dc as Graphics.Dc, cell as Array, x0 as Number, y0 as Number,
            w as Number, h as Number) as Void {
        dc.setClip(x0, y0, w, h);

        // ---- Header ----
        var lFont = labelFont(h);
        var labelH = dc.getFontHeight(lFont);
        dc.drawText(x0 + w / 2, y0 + 1, lFont, cell[C_LABEL] as String, Graphics.TEXT_JUSTIFY_CENTER);

        // ---- Value ----
        var value = cell[C_VALUE] as String;
        var unit = cell[C_UNIT] as String;
        var uFont = unitFont(h);
        var unitW = (unit.length() > 0) ? dc.getTextWidthInPixels(" " + unit, uFont) : 0;
        var font = fitValue(dc, cell, w, h)[0] as Graphics.FontType;
        var valueW = dc.getTextWidthInPixels(value, font);
        var x = x0 + (w - valueW - unitW) / 2;
        var top = y0 + labelH + 1;
        var cy = top + (y0 + h - top) / 2;
        dc.drawText(x, cy, font, value, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        if (unitW > 0) {
            // Unit vertically centred on the number, directly beside it.
            dc.drawText(x + valueW, cy, uFont, " " + unit,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        dc.clearClip();
    }

    // ---------------------------------------------------------------------
    // Cell contents
    // ---------------------------------------------------------------------

    //! @param label Header
    //! @param text  Value text
    //! @return Text (non-numeric) cell with no unit
    private function statusCell(label as String, text as String) as Array {
        return [label, text, "", false];
    }

    //! Prepares the value for one sensor (the caller sets its name).
    //! @param mac     12 hex digits of the sensor
    //! @param reading [tempC, humidity, hPa, timerMs] or null if not heard yet
    //! @param show    RuuviConfig.SHOW_* value
    //! @param scanner Scanner (for the status text)
    //! @param now     System.getTimer()
    //! @return Cell [label, value, unit, numeric] with an empty label
    private function formatReading(mac as String, reading as Array?, show as Number,
            scanner as RuuviScanner, now as Number) as Array {
        if (reading == null) {
            return statusCell("", scanner.getSearchText(mac));
        }
        var age = now - (reading[3] as Number);
        if (age > LOST_DATA_MS) {
            return statusCell("", scanner.getSearchText(mac));
        }

        var t = reading[0] as Float;
        var h = reading[1] as Float;
        var p = reading[2] as Float;
        var mark = (age > STALE_DATA_MS) ? "?" : "";

        // Convert to the configured units (Ruuvi data is °C and hPa).
        var app = getApp();
        var tempText = (app.useFahrenheit() ? (t * 9.0 / 5.0 + 32.0) : t).format("%.1f");
        var tempUnit = app.useFahrenheit() ? "°F" : "°C";
        var presUnit = app.getPressureUnit();
        var presText;
        var presSuffix;
        if (presUnit == RuuviConfig.PRESSURE_INHG) {
            presText = (p * 0.0295300).format("%.2f");
            presSuffix = "inHg";
        } else if (presUnit == RuuviConfig.PRESSURE_MMHG) {
            presText = (p * 0.750062).format("%.0f");
            presSuffix = "mmHg";
        } else {
            presText = p.format("%.0f");
            presSuffix = "hPa";
        }

        if (show == RuuviConfig.SHOW_HUMIDITY) {
            return ["", h.format("%.0f"), "%RH" + mark, true];
        } else if (show == RuuviConfig.SHOW_PRESSURE) {
            return ["", presText, presSuffix + mark, true];
        } else if (show == RuuviConfig.SHOW_ALL) {
            return statusCell("", "T:" + tempText + " H:" + h.format("%.0f") + " P:" + presText + mark);
        }
        return ["", tempText, tempUnit + mark, true];
    }
}
