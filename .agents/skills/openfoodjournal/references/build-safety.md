# Build and data safety on the legacy main branch

This checkout predates the Debug and Preview identity isolation used on current development branches. Its Debug and Release configurations use the same bundle ID (`k3vnc.OpenFoodJournal`), entitlements, production CloudKit container (`iCloud.k3vnc.OpenFoodJournal`), and HealthKit entitlement. Development installs can replace the production app or affect the user's real data.

Do not run local `xcodebuild` for the shipping iOS app or run a development build or preview on the physical iPhone. A connected-device preview on a later checkout previously displaced the installed app and made journal entries disappear from view; shared DerivedData has also caused signing conflicts.

This branch has no hosted iOS Cloud CI workflow. For ongoing development use `testflight`, which has hosted CI, separated app identities, and a dedicated Preview TestFlight UAT lane. Do not claim verification of this branch merely because a different branch builds; report this checkout as unverified if no authorized isolated verification is available.
