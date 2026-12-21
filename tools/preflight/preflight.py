#!/usr/bin/env python3
"""Record a clean Git/image/configuration freeze, without granting acceptance."""

import argparse
import datetime
import json
import os
import re
from pathlib import Path
import subprocess
import sys

MODEL_SHA = "e8518f8b64e5abdd0bdb44e336a4e1367f48803c5a60462baea32dc0d18a2fd7"


# Seller edits, spend controls and the meaning-search index: the runtime reads and writes these.
WRITABLE = sorted("""catalogue_items catalogue_images catalogue_variants variant_identities item_field_values shop_fields import_previews
business_settings setup_profiles knowledge_entries knowledge_gaps llm_attempt_ledgers
llm_budget_windows llm_platform_budgets llm_runtime_controls llm_control_audits search_embeddings""".split())
# B09 publication: the runtime only reads snapshots and versions, and only submits requests.
# The owner-run publisher writes the snapshots, so those tables and the requests use RLS without FORCE.
SNAPSHOTS = sorted("live_business_settings live_catalogue_items live_catalogue_variants live_knowledge_entries live_shop_fields".split())
READ_ONLY = sorted(SNAPSHOTS + ["publication_versions"])
# Owner-only preview transcript projection: append-only with forced RLS.
APPEND_ONLY = ["preview_transcript_turns"]
REQUESTS = "publication_requests"
UNFORCED = sorted(SNAPSHOTS + [REQUESTS])
TABLES = sorted(WRITABLE + READ_ONLY + APPEND_ONLY + [REQUESTS])


def identifier(name):
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]{0,62}", name):
        raise ValueError("Invalid SQL identifier")
    return name


def shops_from(manifest):
    shops = manifest["shops"]
    if not isinstance(shops, list) or not shops:
        raise ValueError("Empty fixture manifest")
    for shop in shops:
        for key in ("account_id", "owner_id"):
            if type(shop[key]) is not int or shop[key] <= 0:
                raise ValueError("Invalid fixture ID")
    return [[s["account_id"], s["owner_id"]] for s in shops]


def probe(name, shops):
    script = Path(__file__).with_name("preflight_probe.rb").read_text(encoding="utf-8")
    result = subprocess.run(["docker", "exec", "-i", name, "bundle", "exec", "rails", "runner", "-"],
                            input=f"shops = {json.dumps(shops)}\n" + script, capture_output=True,
                            text=True, check=True, timeout=90)
    rows = [line[len("PREFLIGHT="):] for line in result.stdout.splitlines() if line.startswith("PREFLIGHT=")]
    if len(rows) != 1:
        raise ValueError("Missing or duplicate runtime probe")
    return json.loads(rows[0])


def command(*args):
    return subprocess.check_output(args, text=True, timeout=60).strip()


def inspect(name):
    return json.loads(command("docker", "inspect", name))[0]


def sql_list(names):
    return ",".join(f"'{identifier(name)}'" for name in names)


def database_sql(role):
    """Receipt query, run as the migrator. Checks the restricted runtime role's grants per table class."""
    role = identifier(role)
    no_writes = (f"NOT has_any_column_privilege('{role}',oid,'INSERT') AND NOT has_any_column_privilege('{role}',oid,'UPDATE') "
                 f"AND NOT has_table_privilege('{role}',oid,'DELETE') AND NOT has_table_privilege('{role}',oid,'TRUNCATE')")
    return f"""WITH inventory AS (
      SELECT c.oid, c.relname, c.relrowsecurity, c.relforcerowsecurity FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='plugent' AND c.relkind IN ('r','p')
    )
    SELECT json_build_object(
      'tables', (SELECT json_agg(relname ORDER BY relname) FROM inventory),
      'grants', has_schema_privilege('{role}', 'plugent','USAGE')
        AND has_function_privilege('{role}', 'plugent.trim_expired_imports()', 'EXECUTE')
        AND (SELECT bool_and(CASE
          WHEN relname IN ({sql_list(READ_ONLY)}) THEN has_table_privilege('{role}',oid,'SELECT') AND {no_writes}
          WHEN relname IN ({sql_list(APPEND_ONLY)}) THEN
            has_table_privilege('{role}',oid,'SELECT') AND has_table_privilege('{role}',oid,'INSERT')
            AND NOT has_any_column_privilege('{role}',oid,'UPDATE') AND NOT has_table_privilege('{role}',oid,'DELETE')
            AND NOT has_table_privilege('{role}',oid,'TRUNCATE')
            AND has_sequence_privilege('{role}','plugent.'||relname||'_id_seq','USAGE')
          WHEN relname = '{REQUESTS}' THEN
            (SELECT bool_and(has_column_privilege('{role}',inventory.oid,col,'INSERT'))
             FROM unnest(ARRAY['account_id','actor_id','expected']) col)
            AND NOT has_any_column_privilege('{role}',oid,'UPDATE') AND NOT has_table_privilege('{role}',oid,'DELETE')
          ELSE has_table_privilege('{role}',oid,'SELECT')
            AND has_table_privilege('{role}',oid,'INSERT')
            AND CASE WHEN relname='catalogue_images' THEN
              (SELECT bool_and(has_column_privilege('{role}',inventory.oid,col,'UPDATE'))
               FROM unnest(ARRAY['photo_embedding','photo_embedding_version','photo_embedding_digest','updated_at']) col)
              ELSE has_table_privilege('{role}',oid,'UPDATE') END
            AND (relname NOT IN ('catalogue_images','catalogue_variants','search_embeddings')
                 OR has_table_privilege('{role}',oid,'DELETE'))
            AND CASE WHEN relname IN ('catalogue_images','import_previews') THEN true
              ELSE has_sequence_privilege('{role}','plugent.'||relname||'_id_seq','USAGE') END
          END) FROM inventory),
      'fee_confirmation', EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='plugent'
                                 AND table_name='business_settings' AND column_name='flat_fee_confirmed' AND is_nullable='NO'),
      'knowledge_scope', (SELECT count(*) = 11 FROM information_schema.columns WHERE table_schema='plugent'
                          AND ((table_name='knowledge_entries' AND column_name IN
                           ('starts_at','topic_id','topic_revision','variant_id','variant_revision','conditions','exceptions','lost_variant'))
                          OR (table_name='business_settings' AND column_name IN
                           ('delivery_mode','fulfillment_method','shop_timezone') AND is_nullable='NO'))),
      'vector_version', (SELECT extversion FROM pg_extension WHERE extname = 'vector'),
      'forced_rls', (SELECT bool_and(relrowsecurity AND (relforcerowsecurity OR relname IN ({sql_list(UNFORCED)})))
                    FROM inventory),
      'superuser', rolsuper, 'bypass_rls', rolbypassrls,
      'create_role', rolcreaterole, 'create_db', rolcreatedb)
      FROM pg_roles WHERE rolname = '{role}'"""


def validate(receipt):
    if receipt["dirty"] or any(not re.fullmatch("[a-f0-9]{64}", receipt[key] or "")
                               for key in ("profile", "fixtures")):
        raise ValueError("Clean candidate and SHA256 pins required")
    for service in ("rails", "sidekiq"):
        row = receipt[service]
        if row["revision"] != receipt["git_sha"]:
            raise ValueError(f"{service}: running revision does not match the Git candidate")
        if row["runtime_role"] != receipt["role"] or row["database"] != receipt["db_name"] or not row["tmpfs"]:
            raise ValueError(f"{service}: restricted role and memory-backed /tmp are required")
        if any(row[k] != receipt[k] for k in ("profile", "fixtures")):
            raise ValueError("Active profile or fixture mismatch")
        if receipt.get("text_only") and row["disabled"] is not True:
            raise ValueError("Explicit photo disablement required")
    if receipt["rails"]["container"] == receipt["sidekiq"]["container"]:
        raise ValueError("Separate Rails and Sidekiq services required")
    if not receipt["rails"]["image"] or receipt["rails"]["image"] != receipt["sidekiq"]["image"]:
        raise ValueError("Rails and Sidekiq must use the same image")
    database = receipt["database"]
    if sorted(database["tables"] or []) != TABLES or database["grants"] is not True or database["isolated"] is not True:
        raise ValueError("Invalid inventory, runtime grants or isolation")
    if database.get('fee_confirmation') is not True:
        raise ValueError('Missing explicit fee confirmation')
    if database.get('knowledge_scope') is not True:
        raise ValueError('Missing knowledge validity, scope or reviewed rates')
    if not database["vector_version"] or database["forced_rls"] is not True:
        raise ValueError("pgvector and forced Plugent RLS are required")
    if any(database[field] is not False for field in ("superuser", "bypass_rls", "create_role", "create_db")):
        raise ValueError("The runtime database role has elevated privileges")
    if receipt["photo_persistence"] != {"save": "", "appendonly": "no"}:
        raise ValueError("Temporary photos must not use Redis persistence")
    if not receipt["photo_tmpfs"]:
        raise ValueError("Temporary photo Redis must use memory-backed /data")
    if receipt.get("text_only"):
        return
    if receipt["model_sha256"] != MODEL_SHA or receipt["model_read_only"] is not True:
        raise ValueError("The pinned encoder model must be mounted read-only")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", default="plugent-naim-phase2")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--runtime-role", default="gate1_runtime")
    parser.add_argument("--migrator-role", default="gate1_migrator")
    parser.add_argument("--database", default="plugent_gate1")
    parser.add_argument("--text-only", action="store_true")
    parser.add_argument("--expected-profile-fingerprint", required=True)
    parser.add_argument("--fixture-manifest", type=Path, required=True)
    for service in ("rails", "sidekiq", "postgres", "preview-photos"):
        parser.add_argument(f"--{service}-container")
    args = parser.parse_args()
    role = identifier(args.runtime_role)
    identifier(args.migrator_role)
    identifier(args.database)
    if role == args.migrator_role:
        raise ValueError("Separate runtime and migrator required")
    manifest = json.loads(args.fixture_manifest.read_text(encoding="utf-8"))
    shops = shops_from(manifest)
    root = Path(command("git", "rev-parse", "--show-toplevel"))
    output = args.output.expanduser().resolve()
    if output == root or root in output.parents:
        raise ValueError("Keep acceptance receipts outside Git")
    if command("git", "status", "--porcelain"):
        raise ValueError("Commit the candidate and use a clean checkout before freezing it")
    receipt = {"role": role, "db_name": args.database, "text_only": args.text_only,
               "profile": args.expected_profile_fingerprint, "fixtures": manifest["sha256"],
               "git_sha": command("git", "rev-parse", "HEAD"),
               "recorded_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
               "project": args.project, "acceptance_status": "pending_independent_review"}
    for service in ("rails", "sidekiq"):
        name = getattr(args, service + "_container") or f"{args.project}-{service}-1"
        info = inspect(name)
        receipt[service] = {
            "container": info["Id"], "image": info["Image"], **probe(name, shops),
            "revision": command("docker", "exec", name, "cat", "/app/.git_sha"),
            "tmpfs": bool((info["HostConfig"].get("Tmpfs") or {}).get("/tmp")),
        }
    receipt["database"] = json.loads(command(
        "docker", "exec", args.postgres_container or f"{args.project}-postgres-1", "psql", "-X", "-A", "-t",
        "-v", "ON_ERROR_STOP=1", "-U", args.migrator_role, "-d", args.database, "-c", database_sql(role)))
    receipt["database"]["isolated"] = all(receipt[s]["isolated"] is True for s in ("rails", "sidekiq"))
    photos = args.preview_photos_container or f"{args.project}-preview-photos-1"
    settings = command("docker", "exec", photos, "redis-cli", "--json", "CONFIG", "GET", "save", "appendonly")
    receipt["photo_persistence"] = json.loads(settings)
    receipt["photo_tmpfs"] = "/data" in (inspect(photos)["HostConfig"].get("Tmpfs") or {})
    if not args.text_only:
        encoder = f"{args.project}-encoder-1"
        receipt["model_sha256"] = command("docker", "exec", encoder, "sha256sum", "/model/vision_model.onnx").split()[0]
        encoder_info = inspect(encoder)
        receipt["encoder_image"] = encoder_info["Image"]
        receipt["model_read_only"] = any(mount["Destination"] == "/model" and mount["RW"] is False
                                         for mount in encoder_info["Mounts"])
    receipt["dirty"] = bool(command("git", "status", "--porcelain")) or command("git", "rev-parse", "HEAD") != receipt["git_sha"]
    validate(receipt)
    receipt["preflight_passed"] = True
    output.parent.mkdir(parents=True, exist_ok=True)
    with os.fdopen(os.open(output, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as handle:
        json.dump(receipt, handle, indent=2)
        handle.write("\n")
    os.chmod(output, 0o600)
    print(f"Preflight passed for {receipt['git_sha']}; independent acceptance remains pending")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, subprocess.SubprocessError) as error:
        print(f"Preflight failed: {error}", file=sys.stderr)
        sys.exit(1)
