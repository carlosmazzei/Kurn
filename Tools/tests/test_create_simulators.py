import importlib.util
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / ".github/actions/prepare-simulator/create_simulators.py"
spec = importlib.util.spec_from_file_location("create_simulators", SCRIPT)
create_simulators = importlib.util.module_from_spec(spec)
spec.loader.exec_module(create_simulators)

PHONE = {"name": "iPhone 17 Pro Max", "identifier": "type.phone"}
WATCH = {"name": "Apple Watch Series 11 (46mm)", "identifier": "type.watch"}


def _runtime(identifier: str, version: str, *types: dict, available: bool = True) -> dict:
    return {"identifier": identifier, "version": version, "isAvailable": available, "supportedDeviceTypes": list(types)}


class CreateSimulatorsTests(unittest.TestCase):
    def setUp(self):
        self.listing = {
            "devicetypes": [PHONE, WATCH],
            "runtimes": [
                _runtime("ios-27-2", "27.2", PHONE),
                _runtime("ios-27-10", "27.10", PHONE),
                _runtime("ios-28-0", "28.0", PHONE, available=False),
                _runtime("watch-27-2", "27.2", WATCH),
            ],
            "devices": {},
        }

    def test_a_missing_device_is_created_on_the_newest_available_runtime_that_supports_it(self):
        self.assertEqual(
            create_simulators.plan([PHONE["name"], WATCH["name"]], self.listing),
            [(PHONE["name"], "type.phone", "ios-27-10"), (WATCH["name"], "type.watch", "watch-27-2")],
        )

    def test_a_device_already_there_is_left_alone(self):
        self.listing["devices"] = {"ios-27-10": [{"name": PHONE["name"], "isAvailable": True}]}
        self.assertEqual(create_simulators.plan([PHONE["name"]], self.listing), [])

    def test_an_unknown_device_or_one_no_runtime_supports_is_refused(self):
        with self.assertRaisesRegex(ValueError, "no simulator device type"):
            create_simulators.plan(["iPhone 99"], self.listing)
        self.listing["runtimes"] = []
        with self.assertRaisesRegex(ValueError, "no installed simulator runtime"):
            create_simulators.plan([PHONE["name"]], self.listing)
