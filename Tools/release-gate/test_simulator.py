"""Tests of simulator.py, which names the iOS simulator the release gate runs the suite on. Run by run.sh before
anything else: python3 -I -m unittest discover -s Tools/release-gate -p 'test_*.py'."""

import unittest

import simulator

RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-"


def device(name: str, udid: str, available: bool = True) -> dict:
    return {"name": name, "udid": udid, "isAvailable": available, "state": "Shutdown"}


class DestinationTests(unittest.TestCase):
    def test_the_first_iphone_on_the_newest_ios(self):
        listing = {"devices": {
            RUNTIME + "26-3": [device("iPhone 17 Pro", "OLD")],
            RUNTIME + "27-2": [device("iPad Pro", "PAD"), device("iPhone 18 Pro", "NEW"), device("iPhone Air", "AIR")],
        }}
        self.assertEqual(simulator.destination(listing), "platform=iOS Simulator,id=NEW")

    def test_versions_compare_as_numbers(self):
        listing = {"devices": {
            RUNTIME + "27-2": [device("iPhone 18 Pro", "TWO")],
            RUNTIME + "27-10": [device("iPhone 18 Pro", "TEN")],
        }}
        self.assertEqual(simulator.destination(listing), "platform=iOS Simulator,id=TEN")

    def test_a_device_named_for_its_owner_or_unavailable_is_left_alone(self):
        listing = {"devices": {RUNTIME + "27-2": [
            device("Release check (18 Pro)", "OWNED"), device("iPhone 18 Pro", "GONE", available=False),
            device("iPhone 17e", "FREE"),
        ]}}
        self.assertEqual(simulator.destination(listing), "platform=iOS Simulator,id=FREE")

    def test_other_platforms_and_runtimes_it_cannot_read_are_skipped(self):
        listing = {"devices": {
            "com.apple.CoreSimulator.SimRuntime.watchOS-12-2": [device("iPhone-shaped watch", "WATCH")],
            RUNTIME + "27-2-iPhone19-4": [device("iPhone 19", "ODD")],
            RUNTIME + "26-3": [device("iPhone 17 Pro", "ONLY")],
        }}
        self.assertEqual(simulator.destination(listing), "platform=iOS Simulator,id=ONLY")

    def test_no_iphone_names_nothing(self):
        self.assertIsNone(simulator.destination({"devices": {RUNTIME + "27-2": [device("iPad Air", "PAD")]}}))
        self.assertIsNone(simulator.destination({"devices": {}}))


if __name__ == "__main__":
    unittest.main()
