# OpenFoodJournal agent guidance

The repository's single source of truth for agent skills is [`.agents/skills/`](.agents/skills/). Do not maintain separate skill copies for individual agent clients.

- Read [the OpenFoodJournal project skill](.agents/skills/openfoodjournal/SKILL.md) before working on the repository. Consult its linked references and relevant documents in `docs/` as needed.
- For SwiftUI work, also read [OpenFoodJournal UI](.agents/skills/openfoodjournal-ui/SKILL.md) and the relevant shared SwiftUI skills in `.agents/skills/`.
- Follow [build and data-safety guidance](.agents/skills/openfoodjournal/references/build-safety.md) for iOS verification. This legacy branch has no iOS Cloud CI or separate Debug identity; do not install its development builds on the physical iPhone. For current iOS development and UAT, work on `testflight` instead.
- Keep the affected project skill and its references current in the same change set as changes to architecture, requirements, models, services, views, API contracts, conventions, or newly discovered gotchas.
- Verify current external API and platform details against their official documentation rather than guessing. Use [the retrospective skill](.agents/skills/retrospective/SKILL.md) for human-facing technical retrospectives when appropriate; these do not replace the living project knowledge.
