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
        service = {"revision": "candidate", "image": "image", "runtime_role": "gate1_runtime", "tmpfs": True, "profile": "a"*64, "fixtures": "b"*64, "disabled": True, "database": "test"}
        self.receipt = {
            "role": "gate1_runtime", "dirty": False, "db_name": "test", "profile": "a"*64, "fixtures": "b"*64, "git_sha": "candidate", "rails": service, "sidekiq": copy.deepcopy(service),
            "database": {"knowledge_scope": True, "fee_confirmation": True, "vector_version": "0.8", "forced_rls": True, "tables": list(preflight.TABLES), "grants": True, "isolated": True, "superuser": False,
                         "bypass_rls": False, "create_role": False, "create_db": False},
            "photo_persistence": {"save": "", "appendonly": "no"}, "photo_tmpfs": True,
            "model_sha256": preflight.MODEL_SHA, "model_read_only": True,
        }

        for name in ("rails", "sidekiq"):
            self.receipt[name]["container"] = name

    def test_same_container_fails(self):
        self.receipt["sidekiq"]["container"] = "rails"
        with self.assertRaises(ValueError):
            preflight.validate(self.receipt)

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


    def test_inventory_covers_publication_and_search_tables(self):
        for name in ("live_catalogue_items", "publication_requests", "publication_versions", "search_embeddings", "preview_transcript_turns"):
            self.assertIn(name, preflight.TABLES)
        self.assertEqual(len(preflight.TABLES), len(set(preflight.TABLES)))
        self.assertFalse(set(preflight.READ_ONLY) & set(preflight.WRITABLE))
        self.assertFalse(set(preflight.APPEND_ONLY) & (set(preflight.READ_ONLY) | set(preflight.WRITABLE)))
        for missing in ("search_embeddings", "live_shop_fields", "preview_transcript_turns"):
            with self.subTest(missing=missing), self.assertRaises(ValueError):
                receipt = copy.deepcopy(self.receipt)
                receipt["database"]["tables"] = [name for name in preflight.TABLES if name != missing]
                preflight.validate(receipt)

    def test_receipt_query_keeps_snapshots_read_only_and_rejects_bad_roles(self):
        sql = preflight.database_sql("gate1_runtime")
        read_only_clause = sql.split("WHEN relname IN (", 1)[1].split(")", 1)[0]
        for name in preflight.READ_ONLY:
            self.assertIn(f"'{name}'", read_only_clause)
        self.assertNotIn("'search_embeddings'", read_only_clause)
        self.assertNotIn("'preview_transcript_turns'", read_only_clause)
        self.assertIn("NOT has_any_column_privilege('gate1_runtime',oid,'INSERT')", sql)
        append_only_clause = sql.split("WHEN relname IN (", 2)[2].split(")", 1)[0]
        self.assertIn("'preview_transcript_turns'", append_only_clause)
        self.assertIn("has_sequence_privilege('gate1_runtime','plugent.'||relname||'_id_seq','USAGE')", sql)
        with self.assertRaises(ValueError):
            preflight.database_sql("gate1_runtime; DROP ROLE x")

    def test_text_only_retains_database_and_service_checks(self):
        self.receipt["text_only"] = True
        del self.receipt["model_sha256"]
        preflight.validate(self.receipt)
        for section, field, value in [
            ("rails", "disabled", False), ("sidekiq", "disabled", False),
            ("database", "tables", ["catalogue_items"]), ("database", "grants", False),
            ("database", "knowledge_scope", False), ("database", "isolated", False), ("database", "fee_confirmation", False), ("database", "forced_rls", False),
            ("database", "superuser", True), ("database", "bypass_rls", True),
            ("sidekiq", "image", "other"), ("rails", "runtime_role", "other"),
            ("rails", "profile", "0" * 64), ("sidekiq", "fixtures", "0" * 64),
            ("rails", "database", "wrong"), ("rails", "tmpfs", False),
        ]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                receipt = copy.deepcopy(self.receipt)
                receipt[section][field] = value
                preflight.validate(receipt)

    def test_dirty_checkout_fails_in_both_modes(self):
        self.receipt["dirty"] = True
        for mode in (True, False):
            self.receipt["text_only"] = mode
            with self.assertRaises(ValueError):
                preflight.validate(self.receipt)

    def test_invalid_identifiers(self):
        self.assertEqual(preflight.identifier("my_role2"), "my_role2")
        for value in ["", "a b", "db;drop", "x'","-d", "1bad", "a" * 64, "x\n"]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                preflight.identifier(value)

    def test_invalid_manifest(self):
        for shops in ([], [{"account_id": "1;drop", "owner_id": 1}], [{"account_id": 1, "owner_id": False}]):
            with self.assertRaises(ValueError):
                preflight.shops_from({"shops": shops})

    def test_missing_gaps(self):
        self.receipt["database"]["tables"].remove("knowledge_gaps")
        with self.assertRaises(ValueError):
            preflight.validate(self.receipt)

    def test_missing_shop_fields(self):
        self.receipt["database"]["tables"].remove("shop_fields")
        with self.assertRaises(ValueError):
            preflight.validate(self.receipt)

    def test_custom_runtime(self):
        self.receipt["role"] = "preview_user"
        for name in ("rails", "sidekiq"):
            self.receipt[name]["runtime_role"] = "preview_user"
        preflight.validate(self.receipt)

    def test_manifest_is_pinned(self):
        for field in ("fixtures", "profile"):
            for value in ("", None, "0" * 64):
                with self.subTest(field=field), self.assertRaises(ValueError):
                    preflight.validate(dict(self.receipt, **{field: value}))


if __name__ == "__main__":
    unittest.main()
