#!/usr/bin/env python3
"""Record a clean Git/image/configuration freeze, without granting acceptance."""

import argparse
import datetime
import json
import os
from pathlib import Path
import subprocess
import sys

MODEL_SHA = "e8518f8b64e5abdd0bdb44e336a4e1367f48803c5a60462baea32dc0d18a2fd7"


def command(*args):
    return subprocess.check_output(args, text=True, timeout=60).strip()


def inspect(name):
    return json.loads(command("docker", "inspect", name))[0]


def validate(receipt):
    for service in ("rails", "sidekiq"):
        row = receipt[service]
        if row["revision"] != receipt["git_sha"]:
            raise ValueError(f"{service}: running revision does not match the Git candidate")
        if row["runtime_role"] != "gate1_runtime" or not row["tmpfs"]:
            raise ValueError(f"{service}: restricted role and memory-backed /tmp are required")
    if receipt["rails"]["image"] != receipt["sidekiq"]["image"]:
        raise ValueError("Rails and Sidekiq must use the same image")
    database = receipt["database"]
    if not database["vector_version"] or database["forced_rls"] is not True:
        raise ValueError("pgvector and forced Plugent RLS are required")
    if any(database[field] is not False for field in ("superuser", "bypass_rls", "create_role", "create_db")):
        raise ValueError("The runtime database role has elevated privileges")
    if receipt["photo_persistence"] != {"save": "", "appendonly": "no"}:
        raise ValueError("Temporary photos must not use Redis persistence")
    if not receipt["photo_tmpfs"]:
        raise ValueError("Temporary photo Redis must use memory-backed /data")
    if receipt["model_sha256"] != MODEL_SHA or receipt["model_read_only"] is not True:
        raise ValueError("The pinned encoder model must be mounted read-only")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", default="plugent-naim-phase2")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    root = Path(command("git", "rev-parse", "--show-toplevel"))
    output = args.output.expanduser().resolve()
    if output == root or root in output.parents:
        raise ValueError("Keep acceptance receipts outside Git")
    if command("git", "status", "--porcelain"):
        raise ValueError("Commit the candidate and use a clean checkout before freezing it")
    receipt = {"git_sha": command("git", "rev-parse", "HEAD"),
               "recorded_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
               "project": args.project, "acceptance_status": "pending_independent_review"}
    for service in ("rails", "sidekiq"):
        name = f"{args.project}-{service}-1"
        info = inspect(name)
        env = dict(value.split("=", 1) for value in info["Config"]["Env"] if "=" in value)
        receipt[service] = {
            "image": info["Image"], "runtime_role": env.get("POSTGRES_USERNAME"),
            "revision": command("docker", "exec", name, "cat", "/app/.git_sha"),
            "tmpfs": bool((info["HostConfig"].get("Tmpfs") or {}).get("/tmp")),
        }
    sql = """SELECT json_build_object(
      'vector_version', (SELECT extversion FROM pg_extension WHERE extname = 'vector'),
      'forced_rls', (SELECT bool_and(relrowsecurity AND relforcerowsecurity)
                    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                    WHERE n.nspname = 'plugent' AND c.relkind = 'r'),
      'superuser', rolsuper, 'bypass_rls', rolbypassrls,
      'create_role', rolcreaterole, 'create_db', rolcreatedb)
      FROM pg_roles WHERE rolname = 'gate1_runtime'"""
    receipt["database"] = json.loads(command(
        "docker", "exec", f"{args.project}-postgres-1", "psql", "-X", "-A", "-t",
        "-v", "ON_ERROR_STOP=1", "-U", "gate1_migrator", "-d", "plugent_gate1", "-c", sql))
    photos = f"{args.project}-preview-photos-1"
    settings = command("docker", "exec", photos, "redis-cli", "--json", "CONFIG", "GET", "save", "appendonly")
    receipt["photo_persistence"] = json.loads(settings)
    receipt["photo_tmpfs"] = "/data" in (inspect(photos)["HostConfig"].get("Tmpfs") or {})
    encoder = f"{args.project}-encoder-1"
    receipt["model_sha256"] = command("docker", "exec", encoder, "sha256sum", "/model/vision_model.onnx").split()[0]
    encoder_info = inspect(encoder)
    receipt["encoder_image"] = encoder_info["Image"]
    receipt["model_read_only"] = any(mount["Destination"] == "/model" and mount["RW"] is False
                                     for mount in encoder_info["Mounts"])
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
