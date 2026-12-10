import copy
import importlib.util
from pathlib import Path
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("preflight", Path(__file__).with_name("preflight.py"))
preflight = importlib.util.module_from_spec(spec)
spec.loader.exec_module(preflight)


class PreflightTests(unittest.TestCase):
    def setUp(self):
        service = {"revision": "candidate", "image": "image", "runtime_role": "gate1_runtime", "tmpfs": True}
        self.receipt = {
            "git_sha": "candidate", "rails": service, "sidekiq": copy.deepcopy(service),
            "database": {"vector_version": "0.8", "forced_rls": True, "superuser": False,
                         "bypass_rls": False, "create_role": False, "create_db": False},
            "photo_persistence": {"save": "", "appendonly": "no"}, "photo_tmpfs": True,
            "model_sha256": preflight.MODEL_SHA, "model_read_only": True,
        }

    def test_consistent_candidate_passes_without_granting_acceptance(self):
        preflight.validate(self.receipt)
        self.assertNotIn("accepted", self.receipt)

    def test_rejects_stale_or_mixed_running_code(self):
        for field, value in (("revision", "old-code"), ("image", "other-image")):
            with self.subTest(field=field), self.assertRaises(ValueError):
                receipt = copy.deepcopy(self.receipt)
                receipt["sidekiq"][field] = value
                preflight.validate(receipt)

    def test_rejects_privileged_database_or_missing_rls(self):
        for field, value in (("superuser", True), ("bypass_rls", True), ("forced_rls", False)):
            with self.subTest(field=field), self.assertRaises(ValueError):
                receipt = copy.deepcopy(self.receipt)
                receipt["database"][field] = value
                preflight.validate(receipt)

    def test_rejects_durable_photo_bytes_or_wrong_model(self):
        for field, value in (("photo_persistence", {"save": "60 1", "appendonly": "no"}),
                             ("photo_tmpfs", False), ("model_read_only", False), ("model_sha256", "other-model")):
            with self.subTest(field=field), self.assertRaises(ValueError):
                receipt = copy.deepcopy(self.receipt)
                receipt[field] = value
                preflight.validate(receipt)

    def test_rejects_unrestricted_role_or_disk_upload_scratch(self):
        for field, value in (("runtime_role", "gate1_migrator"), ("tmpfs", False)):
            with self.subTest(field=field), self.assertRaises(ValueError):
                receipt = copy.deepcopy(self.receipt)
                receipt["rails"][field] = value
                preflight.validate(receipt)


if __name__ == "__main__":
    unittest.main()
