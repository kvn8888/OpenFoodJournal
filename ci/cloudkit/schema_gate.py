#!/usr/bin/env python3
"""Read-only production compatibility gate; additive Development preparation."""
import argparse
import datetime as dt
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

SCHEMA = Path("ci/cloudkit/schema.ckdb")
LOCK = Path("ci/cloudkit/model-contract.json")
CONFIG = Path("ci/release-config.json")


class GateError(Exception):
    pass


def sha(data):
    return hashlib.sha256(data).hexdigest()


def parse_schema(data):
    """Parse Apple's exported record declarations, refusing unknown syntax."""
    text = data.decode().strip()
    if not text.startswith("DEFINE SCHEMA"):
        raise GateError("Not an Apple CloudKit schema export")
    rest = text[len("DEFINE SCHEMA"):].strip()
    records = {}
    while rest:
        match = re.match(r"RECORD TYPE\s+(\w+)\s*\((.*?)\)\s*;", rest, re.S)
        if not match:
            raise GateError("Unsupported schema declaration; review parser before proceeding")
        name, body = match.groups()
        if name in records:
            raise GateError(f"Duplicate record type: {name}")
        fields, grants = {}, set()
        for item in body.split(","):
            item = " ".join(item.split())
            if re.fullmatch(r'GRANT (READ|WRITE|CREATE) TO "[^"]+"', item):
                grants.add(item)
                continue
            field = re.fullmatch(r'("?[\w]+"?) (STRING|BYTES|ASSET|TIMESTAMP|REFERENCE|INT64|DOUBLE|LOCATION|LIST<\w+>)(.*)', item)
            if not field:
                raise GateError(f"Unsupported declaration in {name}")
            key, kind, flags = field.groups()
            key = key.strip('"')
            options = set(flags.split())
            if key in fields or not options <= {"QUERYABLE", "SEARCHABLE", "SORTABLE"}:
                raise GateError(f"Duplicate or unsupported field: {name}.{key}")
            fields[key] = (kind, options)
        if not fields or not grants:
            raise GateError(f"Empty record or permissions: {name}")
        records[name] = (fields, grants)
        rest = rest[match.end():].strip()
    if "Users" not in records:
        raise GateError("Missing Users record type")
    return records


def differences(required, deployed, *, exact=False):
    """Required fields and indexes must exist; permissions must match exactly."""
    errors = []
    for name, (fields, grants) in required.items():
        if name not in deployed:
            errors.append(f"Missing record type {name}")
            continue
        actual, actual_grants = deployed[name]
        if grants != actual_grants:
            errors.append(f"Permission drift in {name}")
        for field, (kind, indexes) in fields.items():
            if field not in actual:
                errors.append(f"Missing field {name}.{field}")
                continue
            actual_kind, actual_indexes = actual[field]
            if kind != actual_kind or not indexes <= actual_indexes:
                errors.append(f"Incompatible field or indexes {name}.{field}")
    if exact:
        errors.extend(differences(deployed, required))
    return sorted(set(errors))


def model_sources():
    sources = {}
    entities = set()
    for path in sorted(Path("OpenFoodJournal").rglob("*.swift")):
        data = path.read_bytes()
        text = data.decode()
        names = re.findall(r"(?m)^\s*@Model\s*\n(?:\s*@[^\n]+\n)*\s*(?:final\s+)?class\s+(\w+)", text)
        if re.search(r"(?m)^\s*@Model\b", text) or re.search(r"CKRecord\s*\(\s*recordType:", text):
            sources[str(path)] = sha(data)
        entities.update("CD_" + name for name in names)
        entities.update(re.findall(r'CKRecord\s*\(\s*recordType:\s*"(\w+)"', text))
    # Also catch changes to which models the app actually registers, without
    # requiring schema approval for unrelated app initialization changes.
    app = Path("OpenFoodJournal/OpenFoodJournalApp.swift").read_text()
    registration = re.findall(r"ModelContainer\s*\(\s*for:\s*(.*?)\s*,\s*configurations:", app, re.S)
    if not registration:
        raise GateError("Cannot identify registered SwiftData models")
    sources["ModelContainer registrations"] = sha("\n".join(" ".join(r.split()) for r in registration).encode())
    if not entities:
        raise GateError("No SwiftData record types found")
    return sources, entities


def check_contract(base=None):
    data = SCHEMA.read_bytes()
    expected = parse_schema(data)
    lock = json.loads(LOCK.read_text())
    sources, entities = model_sources()
    if lock.get("schemaSHA256") != sha(data) or lock.get("modelSources") != sources:
        raise GateError("CloudKit model/schema contract changed: review stored fields, update schema.ckdb if needed, then refresh the contract with an explicit decision")
    if not entities <= expected.keys():
        raise GateError("Schema missing model record types: " + ", ".join(sorted(entities - expected.keys())))
    if not isinstance(lock.get("deploymentRequired"), bool) or not lock.get("decision", "").strip():
        raise GateError("Missing schema deployment decision")
    if base:
        subprocess.check_output(["git", "rev-parse", "--verify", f"{base}^{{commit}}"], text=True)
        prior = subprocess.run(["git", "show", f"{base}:{SCHEMA}"], capture_output=True)
        if prior.returncode == 0:
            old = parse_schema(prior.stdout)
            errors = differences(old, expected)
            if errors:
                raise GateError("Non-additive schema change: " + "; ".join(errors))
            if prior.stdout != data and not lock["deploymentRequired"]:
                raise GateError("Schema changed without declaring deploymentRequired")
            prior_lock = subprocess.run(["git", "show", f"{base}:{LOCK}"], capture_output=True)
            if prior_lock.returncode == 0 and prior.stdout == data:
                previous = json.loads(prior_lock.stdout)
                if previous.get("modelSources") != sources and lock["deploymentRequired"]:
                    raise GateError("Model changed without a schema change: declare deploymentRequired=no with review evidence")
    return data, expected


def run_cktool(command, team, container, environment, file):
    """No token in argv; no provider output in CI logs."""
    if command not in {"export-schema", "validate-schema", "import-schema"} or (
        command != "export-schema" and environment != "development"
    ):
        raise GateError("Only read-only Production operations are permitted")
    if not os.environ.get("CLOUDKIT_MANAGEMENT_TOKEN"):
        raise GateError("AUTH: missing protected CLOUDKIT_MANAGEMENT_TOKEN or AMT secret")
    env = os.environ.copy()
    env.pop("CLOUDKIT_USER_TOKEN", None)
    flags = ["--output-file" if command == "export-schema" else "--file", str(file)]
    try:
        result = subprocess.run(["xcrun", "cktool", command, "--team-id", team, "--container-id", container,
                                 "--environment", environment, *flags], env=env, capture_output=True, timeout=90)
    except (OSError, subprocess.TimeoutExpired):
        raise GateError("TOOL: cktool missing or timed out; retry the release preflight") from None
    if result.returncode or (command == "validate-schema" and b"Schema is valid" not in result.stdout + result.stderr):
        detail = (result.stdout + result.stderr).decode(errors="replace")
        category = "AUTH" if re.search(r"\b(401|403|421)\b|unauthori[sz]ed|unauthenticated|authentication|expired token", detail, re.I) else "TOOL/API"
        raise GateError(f"{category}: cktool {command} failed for {container}/{environment}; check CloudKit token/permissions or Apple service status")


def live_check(lane, output, prepare=False, source_tag=None):
    output.unlink(missing_ok=True)
    data, expected = check_contract()
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    source = head
    if source_tag:
        source = subprocess.check_output(["git", "rev-parse", f"{source_tag}^{{commit}}"], text=True).strip()
        if subprocess.run(["git", "merge-base", "--is-ancestor", source, head]).returncode != 0 or subprocess.run(["git", "diff", "--quiet", source, head, "--", "OpenFoodJournal", "OpenFoodJournal.xcodeproj"]).returncode != 0:
            raise GateError("Candidate app tree differs from verified source")
    config = json.loads(CONFIG.read_text())
    main, preview = config["cloudKitContainerIdentifier"], config["preview"]["cloudKitContainerIdentifier"]
    if main == preview or preview != main + ".preview":
        raise GateError("Unexpected container routing; refusing CloudKit operations")
    container = preview if lane == "preview" else main
    team = config["teamID"]
    with tempfile.TemporaryDirectory() as td:
        exported = Path(td) / "remote.ckdb"
        if prepare:
            targets = [main + ".dev", preview] if lane == "preview" else [main]
            for target in targets:
                exported.unlink(missing_ok=True)
                run_cktool("export-schema", team, target, "development", exported)
                remote = parse_schema(exported.read_bytes())
                if not differences(expected, remote, exact=True):
                    continue
                # Guard against removing fields/indexes or changing grants on import.
                errors = differences(remote, expected)
                if errors:
                    raise GateError(f"Development import blocked for {target}: " + "; ".join(errors))
                run_cktool("validate-schema", team, target, "development", SCHEMA)
                run_cktool("import-schema", team, target, "development", SCHEMA)
                exported.unlink(missing_ok=True)
                run_cktool("export-schema", team, target, "development", exported)
                errors = differences(expected, parse_schema(exported.read_bytes()), exact=True)
                if errors:
                    raise GateError(f"Development import not verified for {target}: " + "; ".join(errors))
                exported.unlink(missing_ok=True)
        exported.unlink(missing_ok=True)
        run_cktool("export-schema", team, container, "production", exported)
        remote_bytes = exported.read_bytes()
        errors = differences(expected, parse_schema(remote_bytes))
        if errors:
            raise GateError(f"SCHEMA: {container}/production is incompatible. Review Deploy Schema Changes in CloudKit Console, then rerun.\n" + "\n".join(errors))
        evidence = {
            "schemaSHA256": sha(data), "exportSHA256": sha(remote_bytes),
            "verifiedAt": dt.datetime.now(dt.timezone.utc).isoformat(),
            "container": container, "environment": "production", "result": "compatible",
            "commitSHA": head, "sourceCommitSHA": source,
        }
        output.write_text(json.dumps(evidence, indent=2) + "\n")
        print(f"CloudKit schema verified: {container}/production ({evidence['schemaSHA256']})")
        if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(summary, "a") as f:
                f.write(f"\nCloudKit schema: compatible — `{container}/production`\n\nSchema SHA-256: `{evidence['schemaSHA256']}`\n")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="command", required=True)
    static = sub.add_parser("check")
    static.add_argument("--base")
    refresh = sub.add_parser("refresh")
    refresh.add_argument("--decision", required=True)
    refresh.add_argument("--deployment-required", choices=["yes", "no"], required=True)
    live = sub.add_parser("live")
    live.add_argument("--lane", choices=["preview", "production"], required=True)
    live.add_argument("--output", type=Path, required=True)
    live.add_argument("--prepare-development", action="store_true")
    live.add_argument("--source-tag")
    args = p.parse_args()
    try:
        if args.command == "refresh":
            data = SCHEMA.read_bytes()
            parse_schema(data)
            sources, _ = model_sources()
            LOCK.write_text(json.dumps({"schemaSHA256": sha(data), "modelSources": sources,
                                        "deploymentRequired": args.deployment_required == "yes",
                                        "decision": args.decision}, indent=2) + "\n")
            check_contract()
        elif args.command == "check":
            check_contract(args.base)
            print("CloudKit model/schema contract verified")
        else:
            live_check(args.lane, args.output, args.prepare_development, args.source_tag)
    except (GateError, ValueError, OSError, subprocess.CalledProcessError) as error:
        print(f"CloudKit gate blocked: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
