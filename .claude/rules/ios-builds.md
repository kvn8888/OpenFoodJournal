# iOS builds

The canonical build and data-isolation rules are in [the OpenFoodJournal build-safety reference](../../.agents/skills/openfoodjournal/references/build-safety.md).

Use Cloud CI for shipping iOS app verification. Do not run local `xcodebuild` or deploy a local development build or preview to the physical iPhone. Authorized device UAT uses OFJ Preview TestFlight. Preserve the separate Debug, Preview, and Release identities and data domains.
