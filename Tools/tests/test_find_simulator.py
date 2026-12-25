import importlib.util
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / ".github/actions/prepare-simulator/find_simulator.py"
spec = importlib.util.spec_from_file_location("find_simulator", SCRIPT)
find_simulator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(find_simulator)


def _runtime(identifier: str, version: str, available: bool = True) -> dict:
    return {"identifier": identifier, "version": version, "isAvailable": available}


def _device(name: str, udid: str) -> dict:
    return {"name": name, "udid": udid, "isAvailable": True}


class FindSimulatorTests(unittest.TestCase):
    def setUp(self):
        self.listing = {
            "runtimes": [
                _runtime("SimRuntime.iOS-27-2", "27.2"),
                _runtime("SimRuntime.iOS-iPhone19-27-2", "27.2"),
                _runtime("SimRuntime.iOS-27-10", "27.10"),
                _runtime("SimRuntime.iOS-28-0", "28.0", available=False),
            ],
            "devices": {
                "SimRuntime.iOS-27-2": [_device("iPhone 17", "old")],
                "SimRuntime.iOS-iPhone19-27-2": [_device("iPhone Duo", "duo")],
                "SimRuntime.iOS-27-10": [_device("iPhone 17", "new")],
                "SimRuntime.iOS-28-0": [_device("iPhone 17", "unavailable")],
            },
        }

    def test_the_newest_available_runtime_with_the_device_wins(self):
        self.assertEqual(find_simulator.find("iPhone 17", self.listing), "new")

    def test_a_runtime_whose_identifier_names_a_device_is_read(self):
        self.assertEqual(find_simulator.find("iPhone Duo", self.listing), "duo")

    def test_a_missing_device_is_not_found(self):
        self.assertIsNone(find_simulator.find("iPhone 99", self.listing))


if __name__ == "__main__":
    unittest.main()
