# Keeping the Docs in Sync

Documentation changes in the same pull request as the code that makes it stale. Two automations
back this up: the code review workflow flags stale docs on every pull request, and the docs sync
workflow opens a follow-up documentation pull request after code lands on `v2` or `main`.

---

## What you update with a code change

| You changed | Update |
| --- | --- |
| Delivered a parity row | its status in `docs/architecture/android-parity.md`, the package map status in `overview.md` |
| Added a feature folder or screen | `docs/features/<feature>.md` (create it), the index in `docs/README.md` |
| Added or removed a repository, seam, view model, or `AppContainer` property | `overview.md` diagram and package map, `playbooks/change-impact-map.md` |
| Touched a section 8 constraint | `overview.md` section 8, and say so in the pull request description |
| Changed a convention | `coding-guidelines.md` first, then the agent definitions in `.claude/agents/` (local files) |
| Changed the build, test, or CI setup | `playbooks/testing.md`, `onboarding.md`, `scripts/validate.sh` comments |
| Made a technology decision | a new ADR in `architecture/decisions/`, linked from overview section 9 |

---

## The docs sync workflow

`.github/workflows/docs-sync.yml` runs on pushes to `v2` and `main` that touch app source or the
Xcode project. Claude reads the diff, decides whether it is architecturally significant, and opens
a pull request on a `docs/auto/sync-<run id>` branch against the pushed branch when it is. A
cosmetic change produces no pull request. It needs the `CLAUDE_CODE_OAUTH_TOKEN` repository secret.

You review and merge that pull request like any other. Its commits start with
`docs: sync architecture documentation`, which the workflow skips so it cannot loop.

---

## Writing rules

The doc-maintainer agent enforces these, and reviewers cite them:

- Verify every path, type name, and command against the repository before writing it.
- Mark planned components `Planned`. Do not describe planned code as if it exists.
- Diagrams are Mermaid in fenced blocks. One question per diagram, about a dozen nodes at most.
- One fact lives in one document. Link to it from everywhere else.
- No em dashes.
