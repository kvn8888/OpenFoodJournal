#!/usr/bin/env python3
"""Validate a widget provisioning profile without printing its contents."""
import datetime
import plistlib
from pathlib import Path
import sys

SENSITIVE_CAPABILITIES = (
    "com.apple.developer.icloud-container-identifiers",
    "com.apple.developer.icloud-services",
    "com.apple.developer.ubiquity-container-identifiers",
    "com.apple.developer.ubiquity-kvstore-identifier",
    "com.apple.developer.healthkit",
    "com.apple.developer.healthkit.access",
    "com.apple.security.application-groups",
)


def validate(profile, expected_app_id, team, parent=None):
    entitlements = profile.get("Entitlements", {})
    if entitlements.get("application-identifier") != expected_app_id:
        raise ValueError("Wrong widget profile application identifier")
    if team not in profile.get("TeamIdentifier", []):
        raise ValueError("Wrong widget profile team")
    if any(entitlements.get(key) for key in SENSITIVE_CAPABILITIES):
        raise ValueError("Widget profile unexpectedly permits shared or sensitive data")
    if entitlements.get("get-task-allow") is not False or profile.get("ProvisionedDevices") or profile.get("ProvisionsAllDevices"):
        raise ValueError("Widget must use an App Store distribution profile")
    expiration = profile.get("ExpirationDate")
    if not isinstance(expiration, datetime.datetime):
        raise ValueError("Widget profile expiration missing")
    if expiration.tzinfo is None:
        expiration = expiration.replace(tzinfo=datetime.timezone.utc)
    if expiration <= datetime.datetime.now(datetime.timezone.utc):
        raise ValueError("Widget profile expired")
    if parent is not None:
        # App Store profiles are bound to the signing distribution certificate.
        # The widget uses the same lane distribution identity as its host.
        parent_certs = set(parent.get("DeveloperCertificates", []))
        widget_certs = set(profile.get("DeveloperCertificates", []))
        if not parent_certs or widget_certs != parent_certs:
            raise ValueError("Widget profile distribution certificate differs from parent")
    if not profile.get("Name") or not profile.get("UUID"):
        raise ValueError("Widget profile name or UUID missing")


def load(path):
    with Path(path).open("rb") as handle:
        return plistlib.load(handle)


if __name__ == "__main__":
    try:
        profile, app_id, team, *parent = sys.argv[1:]
        validate(load(profile), app_id, team, load(parent[0]) if parent else None)
    except (ValueError, TypeError, OSError, plistlib.InvalidFileException) as error:
        raise SystemExit(f"Widget profile validation failed: {error}")
    print("Widget profile identity, distribution and isolation validated.")
