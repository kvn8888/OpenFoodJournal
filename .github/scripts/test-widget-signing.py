#!/usr/bin/env python3
"""Offline tests of Preview-only, least-privilege signing resolution."""
import base64
import copy
import datetime
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
import unittest
from unittest.mock import patch

spec = spec_from_file_location("resolver", Path(__file__).with_name("resolve-preview-widget-profile.py"))
resolver = module_from_spec(spec)
spec.loader.exec_module(resolver)

CERT = b"synthetic-parent-distribution-certificate"
WIDGET_BINARY = b"synthetic-widget-profile"
TEAM = resolver.TEAM
PARENT = {
    "Entitlements": {"application-identifier": TEAM + "." + resolver.PARENT,
                     "get-task-allow": False,
                     "com.apple.developer.icloud-container-identifiers": ["iCloud." + resolver.PARENT]},
    "TeamIdentifier": [TEAM], "DeveloperCertificates": [CERT],
}
WIDGET = {
    "Entitlements": {"application-identifier": TEAM + "." + resolver.BUNDLE, "get-task-allow": False},
    "TeamIdentifier": [TEAM], "DeveloperCertificates": [CERT],
    "ExpirationDate": datetime.datetime.now() + datetime.timedelta(days=10),
    "UUID": "synthetic-widget-id", "Name": "Synthetic Preview widget profile",
}


class FakeAPI:
    def __init__(self, bundle=False, profile=False, cert=True):
        self.bundle = bundle
        self.profile = profile
        self.cert = cert
        self.posts = []

    def list(self, path, params):
        if path == "/v1/bundleIds":
            assert params["filter[identifier]"] == resolver.BUNDLE
            return [{"id": "bundle", "attributes": {"platform": "IOS", "identifier": resolver.BUNDLE}}] if self.bundle else []
        if path == "/v1/bundleIds/bundle/profiles":
            return [{"id": "profile", "attributes": {"profileState": "ACTIVE", "profileType": "IOS_APP_STORE",
                     "profileContent": "synthetic"}}] if self.profile else []
        if path == "/v1/certificates":
            return [{"id": "cert", "attributes": {"certificateType": "DISTRIBUTION",
                     "certificateContent": base64.b64encode(CERT).decode()}}] if self.cert else []
        raise AssertionError("Unexpected API list")

    def request(self, method, path, body):
        assert method == "POST"
        self.posts.append((path, body))
        if path == "/v1/bundleIds":
            assert body["data"]["attributes"]["identifier"] == resolver.BUNDLE
            self.bundle = True
        elif path == "/v1/profiles":
            assert body["data"]["relationships"]["bundleId"]["data"]["id"] == "bundle"
            assert body["data"]["relationships"]["certificates"]["data"] == [{"type": "certificates", "id": "cert"}]
            self.profile = True
        else:
            raise AssertionError("Unexpected mutation")


class WidgetSigningContracts(unittest.TestCase):
    @staticmethod
    def decode(content, directory):
        return WIDGET_BINARY, WIDGET

    def test_reuses_exact_profile_without_creating(self):
        api = FakeAPI(bundle=True, profile=True, cert=False)
        self.assertEqual(resolver.resolve(api, PARENT, None, self.decode), WIDGET_BINARY)
        self.assertEqual(api.posts, [])

    def test_creates_only_preview_resources_then_reuses(self):
        api = FakeAPI()
        self.assertEqual(resolver.resolve(api, PARENT, None, self.decode), WIDGET_BINARY)
        self.assertEqual([path for path, _ in api.posts], ["/v1/bundleIds", "/v1/profiles"])
        self.assertEqual(resolver.resolve(api, PARENT, None, self.decode), WIDGET_BINARY)
        self.assertEqual(len(api.posts), 2)

    def test_conflict_rereads_deterministic_resources(self):
        class ConflictAPI(FakeAPI):
            def request(self, method, path, body):
                super().request(method, path, body)
                raise resolver.Conflict("synthetic concurrent create")
        api = ConflictAPI()
        self.assertEqual(resolver.resolve(api, PARENT, None, self.decode), WIDGET_BINARY)
        self.assertEqual(len(api.posts), 2)

    def test_wrong_parent_or_missing_cert_cannot_mutate(self):
        api = FakeAPI(cert=False)
        with self.assertRaises(resolver.ProvisioningFailure):
            resolver.resolve(api, PARENT, None, self.decode)
        wrong_parent = copy.deepcopy(PARENT)
        wrong_parent["Entitlements"]["application-identifier"] = TEAM + ".k3vnc.OpenFoodJournal"
        with self.assertRaises(resolver.ProvisioningFailure):
            resolver.resolve(api, wrong_parent, None, self.decode)
        self.assertEqual(api.posts, [])

    def test_profile_must_match_and_have_no_shared_data(self):
        resolver.contract.validate(WIDGET, TEAM + "." + resolver.BUNDLE, TEAM, PARENT)
        for key, value in [
            ("application-identifier", TEAM + ".k3vnc.OpenFoodJournal.widgets"),
            ("com.apple.security.application-groups", ["group.production"]),
            ("com.apple.developer.healthkit", True),
            ("get-task-allow", True),
        ]:
            invalid = copy.deepcopy(WIDGET)
            invalid["Entitlements"][key] = value
            with self.assertRaises(ValueError):
                resolver.contract.validate(invalid, TEAM + "." + resolver.BUNDLE, TEAM, PARENT)
        invalid = dict(WIDGET, DeveloperCertificates=[b"synthetic-other-certificate"])
        with self.assertRaises(ValueError):
            resolver.contract.validate(invalid, TEAM + "." + resolver.BUNDLE, TEAM, PARENT)
        expired = dict(WIDGET, ExpirationDate=datetime.datetime.now() - datetime.timedelta(days=1))
        with self.assertRaises(ValueError):
            resolver.contract.validate(expired, TEAM + "." + resolver.BUNDLE, TEAM, PARENT)

    def test_provisioning_requires_exact_trusted_environment(self):
        env = {"GITHUB_ACTIONS": "true", "GITHUB_REF": "refs/heads/testflight",
               "GITHUB_EVENT_NAME": "push", "OFJ_ALLOW_PREVIEW_WIDGET_PROVISIONING": "1",
               "OFJ_EXPECTED_WIDGET_BUNDLE_ID": resolver.BUNDLE,
               "ASC_KEY_ID": "synthetic", "ASC_ISSUER_ID": "synthetic", "ASC_PRIVATE_KEY_B64": "synthetic"}
        with patch.dict("os.environ", env, clear=True):
            resolver.require_trusted_environment()
        for key, value in [
            ("GITHUB_REF", "refs/heads/app-store"), ("GITHUB_EVENT_NAME", "pull_request"),
            ("OFJ_EXPECTED_WIDGET_BUNDLE_ID", "k3vnc.OpenFoodJournal.widgets"),
            ("OFJ_ALLOW_PREVIEW_WIDGET_PROVISIONING", "0")
        ]:
            with patch.dict("os.environ", {**env, key: value}, clear=True), self.assertRaises(resolver.ProvisioningFailure):
                resolver.require_trusted_environment()

    def test_der_to_jose_fixed_width(self):
        r = b"\x00\x80" + b"\x22" * 31  # leading sign byte for large positive r
        s = b"\x01"                    # small positive scalar
        body = b"\x02" + bytes([len(r)]) + r + b"\x02" + bytes([len(s)]) + s
        self.assertEqual(resolver.jose_signature(b"\x30" + bytes([len(body)]) + body),
                         r[1:] + b"\x00" * 31 + s)
        with self.assertRaises(resolver.ProvisioningFailure):
            resolver.jose_signature(b"malformed")


if __name__ == "__main__":
    unittest.main()
