//
// RuuviWatchdogTest.mc
//
// Unit tests for the scan watchdog's restart policy (RuuviWatchdog). See
// RuuviConfigTest.mc for how to run them.
//
import Toybox.Lang;
import Toybox.Test;

(:test)
module RuuviWatchdogTest {

    (:test)
    function intervalBacksOffToMax(logger as Logger) as Boolean {
        return RuuviWatchdog.restartInterval(0) == 30000
            && RuuviWatchdog.restartInterval(1) == 60000
            && RuuviWatchdog.restartInterval(2) == 60000
            && RuuviWatchdog.restartInterval(50) == 60000;
    }

    (:test)
    function noRestartWhileSensorsHeard(logger as Logger) as Boolean {
        // Last broadcast 30 s ago: not a stall (slow advertisers exist).
        return !RuuviWatchdog.restartDue(200000, 170000, 0, 0);
    }

    (:test)
    function restartAfterStall(logger as Logger) as Boolean {
        // Nothing for 45 s, last restart 30 s ago: restart.
        return RuuviWatchdog.restartDue(200000, 155000, 170000, 0)
            && !RuuviWatchdog.restartDue(200000, 155001, 170000, 0);
    }

    (:test)
    function restartsAreSpacedOut(logger as Logger) as Boolean {
        // Stalled for 100 s: the gap since the last restart decides.
        return !RuuviWatchdog.restartDue(200000, 100000, 171000, 0)
            && RuuviWatchdog.restartDue(200000, 100000, 170000, 0)
            && RuuviWatchdog.restartDue(200000, 100000, 140000, 1)
            && !RuuviWatchdog.restartDue(200000, 100000, 140001, 1)
            && RuuviWatchdog.restartDue(200000, 100000, 140000, 5);
    }

    (:test)
    function handlesTimerWrap(logger as Logger) as Boolean {
        // System.getTimer() wraps; differences still work across the wrap.
        var now = -2147483648 + 3000;     // 3 s after the wrap
        var last = 2147483647 - 49000;    // about 52 s before now
        return RuuviWatchdog.restartDue(now, last, last, 0);
    }
}
