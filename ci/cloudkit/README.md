# CloudKit schema contract (#60)

The checked-in `schema.ckdb` is the reviewed, additive CloudKit schema for the
current SwiftData model. Initial source: the owner's identical main Development
and Production exports, extended by the five SavedFood fields for build 27.
Apple accepted the file in .dev Development. The owner confirmed bidirectional
Preview Production sync, including high-resolution food images. This is a schema
definition only; it contains no journal records or credentials.

## Change a persisted model

- Compare the previous schema with the current SwiftData model. For new
  attributes, verify the Core Data-generated CloudKit field types (including
  binary asset companions) in an isolated development store. Do not hand-guess
  a novel mapping. Retain deprecated fields and existing security grants.
- Update `schema.ckdb` if needed. Refresh the reviewed source inventory:

  ```sh
  python3 ci/cloudkit/schema_gate.py refresh --deployment-required yes --decision 'Describe additive fields and generation/validation evidence'
  ```

  Use `no` with a reason when the changed model file does not alter CloudKit.
  The conservative inventory fingerprints files containing @Model or direct
  CKRecord construction, plus model registration. A method-only edit in such
  a file also requires this lightweight review. It is not a Swift compiler or
  proof of field mapping; reviewers must reconcile the model and schema.
- PR CI checks the model inventory, schema hash, record type coverage and
  additive compatibility with its base. Unknown schema syntax fails closed.
  Existing field/index removals, field-type changes, or grant changes fail.
  Run `python3 -m unittest discover -s ci/cloudkit -p 'test_*.py'`.

## Protected release workflow

Create an Apple CloudKit **Management Token** in CloudKit Console > account
Settings, and set it directly as the `CLOUDKIT_MANAGEMENT_TOKEN` secret in both
GitHub environments `testflight-internal` and `app-store-production`. The existing `AMT` secret is accepted as an alias; the full name takes precedence when both exist. Do not
commit or print it; rotate when revoked or expired. The official [Apple CLI
sample](https://github.com/apple/sample-cloudkit-tooling/tree/main/cktool-cli)
documents the environment-variable authentication. No user token is used by CI.

The Preview release preflight reads .dev Development and .preview Development;
the production release preflight reads main Development. If a Development schema
is outdated and adding the checked-in file preserves every existing field,
index, and grant, it validates the file with Apple, imports it, and re-exports
to verify. An extra or changed Development declaration blocks automatic import
rather than overwriting or resetting it. .dev Production is unused.

Before allocating any build number or uploading/staging a binary, the release
preflight exports the exact target Production schema and checks the complete
required record/field/type/index inventory and permissions. Extra fields are
allowed for forward compatibility; required permissions must match. It stores
a receipt containing the canonical schema SHA-256, live export SHA-256, UTC
verification time, target container/environment, commit/source commit and
result in the immutable release manifest. Reused production candidates receive
fresh verification evidence; their published manifests are not rewritten.
An earlier Preview tag without a receipt can be promoted only after the
existing exact app-tree verification and the new live Production gate.

Missing credentials, API errors or timeouts, parse errors and incompatible
schema all block distribution. No production mutation, user records, health
data, local build or physical-device install is performed by the gate.

To verify a deployed schema without uploading any app, dispatch the existing
**Release Credential Check** with `schema_only=true` on `testflight` (Preview)
or `app-store` (main, protected approval). This is read-only, including
Development. The resulting artifact records the verified schema.

## Owner-approved Production deployment

1. Back up existing Preview journals before enabling a previously empty schema.
2. In CloudKit Console select the exact container and Development environment.
3. Review **Deploy Schema Changes** against the PR schema diff. Deploy only
   the reviewed additive changes. Do not reset any environment or copy records.
4. Re-export Production or dispatch the schema-only check. Rerun the blocked
   release job after successful verification. Do not disable or bypass the gate.
5. If an older app must be restored, retain the additive server schema and use
   the last compatible binary. Production fields cannot be removed. Never
   route another build lane into the production journal container.

Apple's [schema deployment](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema)
and [text schema](https://developer.apple.com/documentation/cloudkit/integrating-a-text-based-schema-into-your-workflow)
documentation explain the forward-only boundary.

## Signed account compatibility probe (separate from schema verification)

A management token cannot test private CloudKit records. Apple's [automation
documentation](https://developer.apple.com/icloud/cloudkit/automating/) says user
tokens are short-lived and require interactive authentication. Do not put an
owner's personal test-account credentials in the CI release environment. Do not
inject hand-crafted Core Data mirror records, which would not exercise SwiftData
relationship encoding.

For a schema-changing release, use the isolated signed Preview app first and a
protected internal production RC on two authorized devices with a dedicated test
Apple Account before external distribution. Record the build, schema hash,
container and environment, UTC time and pass/fail; never record data/credentials.
Use a fresh UUID-prefixed label `OFJ-schema-canary-<UUID>` and create only test
records through the actual app:

- Create a saved food without optional brand/art; confirm it appears on B.
- Edit it and generate an original icon; verify B can open the full image.
- Log the food on A; confirm the entry is associated with the correct day on B.
- Edit the synthetic journal entry on B; confirm A receives it.
- Remove only this run's synthetic journal entry and saved food, and confirm
  removal on both. Leave other entries, foods, and accounts untouched.

A successful local save or account status is not a successful transfer. Record
actual arrival and, in Preview, observed successful matched import/export
events if available (see docs/preview-icloud-event-probe.md). Device testing
must not erase or reinstall an existing production or Preview app.

### Optional automated server-field canary

The existing Release Credential Check also accepts `schema_only=true` and
`run_synthetic_probe=true`. Use only with an explicitly authorized dedicated
test Apple Account: put the short-lived CloudKit user token in the protected
environment secret `CLOUDKIT_CANARY_USER_TOKEN` and that account's verified
CloudKit user record name in `CLOUDKIT_CANARY_USER_ID`. The script checks the
session identity before writing anything. Remove the short-lived token once
done; ordinary releases never receive either secret.

The pinned Apple CKTool JS SDK runs a bounded server CRUD probe after successful
schema verification. It creates one UUID-named private custom zone outside
Core Data's mirror, creates a synthetic day, linked entry and saved food,
reads only its own fields, verifies the optional fields and binary references,
updates the food, and removes only its own generated records and zone. Operation
timeouts or failed cleanup block the probe; its logs identify only the generated
zone for owner inspection, never credentials or user data. The probe writes a
separate hash-bound evidence artifact. Offline tests exercise cleanup and wrong
account refusal with a fake API.

This server-field canary is not a substitute for the signed-device SwiftData
round trip described above: it checks server field compatibility, not SwiftData
default-value assignment, relationship encoding, or asset hydration. A live run
still requires the dedicated account and explicit workflow dispatch; do not
claim a live pass from offline fixtures.
