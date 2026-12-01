# OpenFoodJournal agent guidance

The repository's single source of truth for agent skills is [`.agents/skills/`](.agents/skills/). Do not maintain separate skill copies for individual agent clients.

- Read [the OpenFoodJournal project skill](.agents/skills/openfoodjournal/SKILL.md) before working on the repository. Consult its linked references and relevant documents in `docs/` as needed.
- For SwiftUI work, also read [OpenFoodJournal UI](.agents/skills/openfoodjournal-ui/SKILL.md) and the relevant shared SwiftUI skills in `.agents/skills/`.
- Follow [build and data-safety guidance](.agents/skills/openfoodjournal/references/build-safety.md) for iOS verification. Use Cloud CI rather than building the shipping app locally or running local development builds on the physical device; authorized device UAT uses OFJ Preview TestFlight.
- Keep the affected project skill and its references current in the same change set as changes to architecture, requirements, models, services, views, API contracts, conventions, or newly discovered gotchas.
- Verify current external API and platform details against their official documentation rather than guessing. Use [the retrospective skill](.agents/skills/retrospective/SKILL.md) for human-facing technical retrospectives when appropriate; these do not replace the living project knowledge.

## Owner review rules

- Deliver the issue's requested scope. A memo, spike, or starter is not authorization for full implementation; return evidence and wait at any specified decision gate.
- Attempt the real platform path and record evidence before adopting a fallback. Never ship hedging comments or permanent unavailable placeholders in place of an unrun spike.
- Give new modes a scoped component/state and switch at the boundary; do not scatter mode flags through feature paths. Reuse existing views, styles, aliases, converters, and native components before adding replacements.
- Keep tooling proportional. A new workflow or script over approximately 100 lines needs a product reason in the PR; delete comparison tooling when the experiment ends.
- Keep app-code changes under approximately 800 lines per PR; split larger work. Open independent, reviewable PRs against `testflight`, not a large combined stack. Wait for hosted CI, and preserve owner approval gates.
- For UI changes, attach hosted screenshots of the changed interactive states, including menus and previews. Use the existing screenshot gallery and `ci:screenshots` for context-menu routes rather than new recording infrastructure.
- PR descriptions must state user-visible change, deliberate non-goals, deletions, and verification including limitations. Prefer detailed screen paths, test actions, and expected behavior in Preview descriptions.
