"""Checks that a FIT file contains the RuuviSensor developer fields.

Usage:  python checkfit.py [file.fit]     (default: newest file in ..\\logs\\fit)

Needs the Garmin FIT SDK:  python -m pip install garmin-fit-sdk

Prints every developer field the file declares, then for each one how many
records carry a valid value (FIT's "invalid" float is NaN) and the first, last,
min and max values. Exit code 0 if at least one developer field has valid
values, 1 if the file has none, 2 on errors.
"""
import math
import os
import sys

try:
    from garmin_fit_sdk import Decoder, Stream
except ImportError:
    print("garmin-fit-sdk is not installed: python -m pip install garmin-fit-sdk")
    sys.exit(2)


def newest_fit():
    folder = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "logs", "fit")
    files = [os.path.join(folder, f) for f in os.listdir(folder) if f.lower().endswith(".fit")]
    return max(files, key=os.path.getmtime) if files else None


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else newest_fit()
    if not path or not os.path.exists(path):
        print("No FIT file found. Run getfit.bat first.")
        return 2
    print("File:", path, "(%d bytes)" % os.path.getsize(path))

    checker = Decoder(Stream.from_file(path))
    if not checker.is_fit() or not checker.check_integrity():
        print("Not a valid FIT file (header or CRC check failed).")
        return 2
    # The integrity check consumes the stream, so decode with a fresh one.
    messages, errors = Decoder(Stream.from_file(path)).read()
    if errors:
        print("Decode errors:", errors)
        return 2

    records = messages.get("record_mesgs", [])
    print("Records:", len(records))
    sessions = messages.get("session_mesgs", [])
    if sessions and sessions[0].get("total_elapsed_time") is not None:
        print("Activity length: %.0f s" % sessions[0]["total_elapsed_time"])

    # Developer field key = index of its field_description message.
    descriptions = messages.get("field_description_mesgs", [])
    if not descriptions:
        print("\nNo developer fields declared: the app wrote nothing to this file.")
        return 1
    print("\nDeveloper fields declared:")
    for i, d in enumerate(descriptions):
        print("  [%d] number %s  name '%s'  units '%s'" % (
            i, d.get("field_definition_number"), d.get("field_name"), d.get("units")))

    print("\nValues in record messages:")
    any_valid = False
    for i, d in enumerate(descriptions):
        values = []
        for r in records:
            v = (r.get("developer_fields") or {}).get(i)
            values.append(v)
        present = [v for v in values if v is not None]
        valid = [v for v in present if isinstance(v, (int, float)) and not math.isnan(v)]
        label = "  '%s'" % d.get("field_name")
        if not valid:
            print("%s: %d of %d records have the field, none with a valid value" % (
                label, len(present), len(records)))
            continue
        any_valid = True
        print("%s: %d of %d records valid, first %.2f last %.2f min %.2f max %.2f %s" % (
            label, len(valid), len(records), valid[0], valid[-1], min(valid), max(valid),
            d.get("units") or ""))

    print("\nRESULT:", "OK, sensor temperatures are in the file" if any_valid
          else "FAIL, no valid developer field values")
    return 0 if any_valid else 1


if __name__ == "__main__":
    sys.exit(main())
