#!/usr/bin/env python3
"""Resolve or create only the explicitly approved Preview widget App ID/profile.

Called only by the trusted testflight-internal deploy job after validating the
Preview app record. Uses existing ASC team-key authentication and the parent
App Store profile's distribution certificate. Never prints JWT, key, API
response bodies, or profile bytes. Does not change capabilities, certificates,
existing profiles, any production resource, or GitHub secrets.
"""
import base64
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

from importlib.util import module_from_spec, spec_from_file_location

spec = spec_from_file_location("widget_profile_contract", Path(__file__).with_name("verify-widget-profile.py"))
contract = module_from_spec(spec)
spec.loader.exec_module(contract)

TEAM = "83B48K23H4"
PARENT = "k3vnc.OpenFoodJournal.preview"
BUNDLE = PARENT + ".widgets"
HOST = "https://api.appstoreconnect.apple.com"


class ProvisioningFailure(Exception):
    pass


class Conflict(ProvisioningFailure):
    pass


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def decode64(value):
    return base64.b64decode("".join(value.split()), validate=True)


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def jose_signature(der):
    """Convert OpenSSL's P-256 DER ECDSA signature to JOSE's fixed r||s."""
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2:
        raise ProvisioningFailure("Unexpected ES256 signature format")
    result = bytearray()
    offset = 2
    for _ in range(2):
        if offset + 2 > len(der) or der[offset] != 2:
            raise ProvisioningFailure("Unexpected ES256 integer")
        count = der[offset + 1]
        offset += 2
        if count == 0 or offset + count > len(der):
            raise ProvisioningFailure("Unexpected ES256 integer length")
        integer = der[offset:offset + count]
        offset += count
        if integer[0] & 0x80:
            raise ProvisioningFailure("Unexpected negative ES256 integer")
        magnitude = integer.lstrip(b"\x00")
        if not magnitude or len(magnitude) > 32:
            raise ProvisioningFailure("Unexpected ES256 scalar width")
        result.extend(magnitude.rjust(32, b"\x00"))
    if offset != len(der):
        raise ProvisioningFailure("Unexpected trailing ES256 signature bytes")
    return bytes(result)


def token(private_key):
    now = int(time.time())
    header = dict(alg="ES256", kid=os.environ["ASC_KEY_ID"], typ="JWT")
    payload = dict(iss=os.environ["ASC_ISSUER_ID"], iat=now, exp=now + 300, aud="appstoreconnect-v1")
    def encode(value):
        return b64url(json.dumps(value, separators=(",", ":")).encode())
    message = encode(header) + b"." + encode(payload)
    # Key path only appears in subprocess args; the key and signature remain
    # in a private temp directory / process memory.
    signed = subprocess.run(["/usr/bin/openssl", "dgst", "-sha256", "-sign", str(private_key)],
                            input=message, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    if signed.returncode:
        raise ProvisioningFailure("Could not sign ASC request")
    return (message + b"." + b64url(jose_signature(signed.stdout))).decode()


class Apple:
    def __init__(self, private_key):
        self.private_key = private_key
        self.opener = build_opener(NoRedirect())

    def request(self, method, path, body=None):
        url = HOST + path if path.startswith("/v1/") else path
        location = urlsplit(url)
        if (location.scheme, location.netloc) != ("https", "api.appstoreconnect.apple.com"):
            raise ProvisioningFailure("Unexpected Apple API pagination host")
        if not location.path.startswith(("/v1/bundleIds", "/v1/certificates", "/v1/profiles")):
            raise ProvisioningFailure("Unexpected Apple API resource")
        if method == "POST" and location.path not in ("/v1/bundleIds", "/v1/profiles"):
            raise ProvisioningFailure("Unapproved Apple mutation")
        req = Request(url, data=None if body is None else json.dumps(body).encode(),
                      method=method, headers={"Authorization": "Bearer " + token(self.private_key),
                                              "Content-Type": "application/json",
                                              "Accept": "application/json"})
        try:
            with self.opener.open(req, timeout=30) as response:
                return json.loads(response.read(8_000_001))
        except HTTPError as error:
            if error.code == 409 and method == "POST":
                raise Conflict("Apple reported a create conflict; rechecking existing Preview resources")
            # Never echo backend raw response or signed request.
            raise ProvisioningFailure(f"Apple API returned HTTP {error.code} for {method} {location.path.split('/')[2]}")
        except URLError:
            raise ProvisioningFailure("Apple API request did not complete; rerun to resolve existing resources")

    def list(self, path, params):
        next_page = path + "?" + urlencode(params)
        for _ in range(20):
            response = self.request("GET", next_page)
            yield from response.get("data", [])
            next_page = (response.get("links") or {}).get("next")
            if not next_page:
                return
        raise ProvisioningFailure("Apple API pagination exceeded limit")


def validate_parent(parent):
    entitlements = parent.get("Entitlements", {})
    if (entitlements.get("application-identifier") != f"{TEAM}.{PARENT}" or
        TEAM not in parent.get("TeamIdentifier", []) or
        entitlements.get("get-task-allow") is not False or
        entitlements.get("com.apple.developer.icloud-container-identifiers") != ["iCloud.k3vnc.OpenFoodJournal.preview"]):
        raise ProvisioningFailure("Supplied parent profile is not the isolated Preview App Store profile")
    certs = parent.get("DeveloperCertificates", [])
    if len(certs) != 1 or not isinstance(certs[0], bytes):
        raise ProvisioningFailure("Preview parent distribution profile must specify exactly one certificate")
    return certs[0]


def find_bundle(api):
    rows = list(api.list("/v1/bundleIds", {"filter[identifier]": BUNDLE, "limit": 200,
                                          "fields[bundleIds]": "identifier,platform,seedId"}))
    if any(row.get("attributes", {}).get("identifier") != BUNDLE for row in rows):
        raise ProvisioningFailure("Apple returned an unexpected bundle identifier for Preview filter")
    if len(rows) > 1:
        raise ProvisioningFailure("Multiple exact Preview widget bundle IDs")
    if not rows:
        return None
    attr = rows[0]["attributes"]
    if attr.get("platform") not in ("IOS", "UNIVERSAL") or (attr.get("seedId") and attr["seedId"] != TEAM):
        raise ProvisioningFailure("Existing Preview widget App ID is not on the expected platform/team")
    return rows[0]["id"]


def ensure_bundle(api):
    found = find_bundle(api)
    if found:
        return found
    try:
        api.request("POST", "/v1/bundleIds", {"data": {"type": "bundleIds", "attributes": {
            "identifier": BUNDLE, "name": "OFJ Preview Widgets", "platform": "IOS"}}})
    except Conflict:
        pass
    # Re-read independent of mutation response; no blind duplicate retries.
    for _ in range(4):
        found = find_bundle(api)
        if found:
            return found
        time.sleep(2)
    raise ProvisioningFailure("Could not uniquely resolve Preview widget App ID after registration")


def read_profile_bytes(content, directory):
    binary = decode64(content)
    candidate = directory / "candidate.mobileprovision"
    candidate.write_bytes(binary)
    result = subprocess.run(["/usr/bin/security", "cms", "-D", "-i", str(candidate)],
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    if result.returncode:
        raise ValueError("Widget profile CMS decoding failed")
    return binary, plistlib.loads(result.stdout)


def find_profile(api, bundle_id, parent, directory, profile_decoder=read_profile_bytes):
    path = "/v1/bundleIds/" + bundle_id + "/profiles"
    rows = api.list(path, {"fields[profiles]": "profileState,profileType,profileContent,expirationDate", "limit": 200})
    candidates = []
    for row in rows:
        attr = row.get("attributes", {})
        if attr.get("profileType") != "IOS_APP_STORE" or attr.get("profileState") != "ACTIVE":
            continue
        try:
            binary, decoded = profile_decoder(attr.get("profileContent", ""), directory)
            contract.validate(decoded, f"{TEAM}.{BUNDLE}", TEAM, parent)
        except (ValueError, TypeError, plistlib.InvalidFileException):
            continue
        candidates.append((decoded["ExpirationDate"], row["id"], binary))
    if not candidates:
        return None
    return max(candidates, key=lambda item: (item[0], item[1]))[2]


def find_certificate(api, expected):
    rows = api.list("/v1/certificates", {"filter[certificateType]": "DISTRIBUTION,IOS_DISTRIBUTION",
               "fields[certificates]": "certificateType,certificateContent,activated,expirationDate", "limit": 200})
    matches = []
    for row in rows:
        attr = row.get("attributes", {})
        if attr.get("certificateType") not in ("DISTRIBUTION", "IOS_DISTRIBUTION") or attr.get("activated") is False:
            continue
        try:
            binary = decode64(attr.get("certificateContent", ""))
        except (ValueError, TypeError):
            continue
        if binary == expected:
            matches.append(row["id"])
    if len(matches) != 1:
        raise ProvisioningFailure("Could not uniquely match existing parent distribution certificate in Apple account")
    return matches[0]


def resolve(api, parent, directory, profile_decoder=read_profile_bytes):
    cert = validate_parent(parent)
    # First reuse an existing cryptographically decoded, matching profile.
    bundle_id = find_bundle(api)
    if bundle_id:
        existing = find_profile(api, bundle_id, parent, directory, profile_decoder)
        if existing is not None:
            print("Reused valid Preview widget profile.")
            return existing
    # If creation is needed, validate certificate access first: if ASC key
    # lacks signing authority, fail before creating any Apple resource.
    cert_id = find_certificate(api, cert)
    bundle_id = bundle_id or ensure_bundle(api)
    # Another trusted job might have created it during the earlier lookup.
    existing = find_profile(api, bundle_id, parent, directory, profile_decoder)
    if existing is not None:
        print("Reused valid Preview widget profile.")
        return existing
    identity = hashlib.sha256(cert).hexdigest()[:12]
    # Separate a new generation from an expired profile without deleting or
    # replacing an existing one. A conflict is resolved by rereading only.
    name = f"OFJ Preview Widgets App Store {identity} {time.strftime('%Y%m%d', time.gmtime())}"
    try:
        api.request("POST", "/v1/profiles", {"data": {"type": "profiles",
            "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
                "certificates": {"data": [{"type": "certificates", "id": cert_id}]}
            }}})
    except Conflict:
        pass
    for _ in range(4):
        existing = find_profile(api, bundle_id, parent, directory, profile_decoder)
        if existing is not None:
            print("Resolved new valid Preview widget profile.")
            return existing
        time.sleep(2)
    raise ProvisioningFailure("No validated Preview widget profile after creation; check App ID capabilities and Apple access")


def require_trusted_environment():
    if (os.environ.get("GITHUB_ACTIONS") != "true" or
        os.environ.get("GITHUB_REF") != "refs/heads/testflight" or
        os.environ.get("GITHUB_EVENT_NAME") not in ("push", "workflow_dispatch") or
        os.environ.get("OFJ_ALLOW_PREVIEW_WIDGET_PROVISIONING") != "1" or
        os.environ.get("OFJ_EXPECTED_WIDGET_BUNDLE_ID") != BUNDLE):
        raise ProvisioningFailure("Apple provisioning is limited to the approved protected Preview deploy")
    if not all(os.environ.get(name) for name in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY_B64")):
        raise ProvisioningFailure("Protected Preview ASC credentials unavailable")


def main(parent_path, output):
    require_trusted_environment()
    parent = contract.load(parent_path)
    validate_parent(parent)
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="ofj-preview-widget-", dir=os.environ["RUNNER_TEMP"]) as temp:
        directory = Path(temp)
        key = directory / "auth.p8"
        key.write_bytes(decode64(os.environ["ASC_PRIVATE_KEY_B64"]))
        binary = resolve(Apple(key), parent, directory)
        output.write_bytes(binary)


if __name__ == "__main__":
    try:
        main(Path(sys.argv[1]), Path(sys.argv[2]))
    except ProvisioningFailure as error:
        raise SystemExit(str(error))
    except (ValueError, TypeError, KeyError, OSError, plistlib.InvalidFileException):
        raise SystemExit("Preview widget profile resolution failed; inspect credential/access and input setup")
