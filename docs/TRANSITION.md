# Plugent transition

Source snapshot [b82d2b9](https://github.com/pointfex-hq/plugent/commit/b82d2b9319cc6628feb1d960698244b04ec33354) includes the December 18 snapshot and four database migrations. Use a separate checkout, Compose project and data volumes. Keep the old checkout, local changes, both stashes, ignored environment files, uploads and databases untouched.

## 19 December 2026

- Verified the remote source revision and both local stashes. Matched checkout hashes and staged and unstaged changes across relocation.
- Preserve the old dev branch. Leave main unchanged until a clean checkout has passed the startup, upgrade, recovery and product checks. Create the new integration branch from the tested result.
- Keep Owner and Platform Admin as the product roles. Preserve message transport and model agents. Keep the Messenger connection independent and all external sends disabled during cleanup.
- Maintain README, AGENTS, SYSTEM and ROADMAP. Retain additional reference documents when useful for another PC or a complex task. Mark completed references with a date, scope and current replacement. No line limits.

## Migration map

| Previous location | Destination or decision |
|---|---|
| plan/gate-1 | ops/local contains a single source image configuration, host relay and two runtime SQL scripts. Eight Rails specs follow the new grants path. |
| plan/phase-2-improvements/harnesses | tools/agent keeps comparison, offline and concurrency code. Historical live probes stay in the backup. |
| plan/phase-2-acceptance | tools/preflight keeps the preflight program and checks. |
| docs and plan | Preserve the complete previous versions outside the checkout. Retire old reports, ZIPs and duplicated instructions. Two metadata-only fixture tests retire with those files. No independent data enters development. |
| PlugentBrain | Preserve the application, provider adapters, media, locales, Facebook pipeline and notices. Archive historical delivery examples, old automation, upstream templates and retired screens. Defer branding and module extraction. |
| Product roles | Gate the workspace and catalogue on owner rights, deny staff invitations and role edits, remove menu and shortcut entries, and preserve platform controls. No account deletion or automatic promotion. Legacy host membership and team code remain for compatibility. |

The private backup contains a path manifest and the original versions of changed files. Never commit the backup. The separate provider experiment is excluded. Keep the original PC checkout and all stashes until any unique changes have been resolved.

## Verification log

- The original dev checkout was clean with two stashes and six ignored entries. The working copy includes staged, unstaged and new files. Review all three before preparing a PR.
- The combined run used `node scripts/local.cjs test --reuse-test-image plugentbrain:pramit-phase1-fixed-dev`. Current sources ran against an isolated schema with compiled assets. Rails ran 614 examples including mocked Facebook event, parser and message tests. There were zero failures and six skips (five MFA cases and opt-in Groq). Vue passed 86 tests across eight files including both shortcuts. The scorecard passed 29 tests with 487 assertions. Python passed 14 preflight tests. Git diff checks passed.
- The 390px browser showed AB-1 changing from ৳950 to ৳990 and a separate ৳120 delivery response. A combined two-unit quote was unavailable offline. A direct photo request returned 503. Handoff used owner wording and resume succeeded.
- Broad lint remains open. RuboCop reported 2,675 offenses. ESLint reported 3,584 formatting errors and 39 warnings with default line endings. Avoid a repository-wide formatting change during transition.
- Still unverified are a second PC, a clean dependency build of the standard test image, running an older application against restored data, and a paired upload restore. Live provider and Messenger trials require separate authorization. Keep the original checkout and backup until owner review.

For rollback, stop the new stack and reopen the unchanged original checkout. Never point older code at an upgraded database without a tested restore.

## Permanent checkout audit

- Working copy at D:\Projects\plugent-clean, original at D:\Projects\plugent and recovery material at D:\Projects\plugent-backup. Based on b82d2b9 with local edits.
- Retired the Teams onboarding card, team mutation routes, assignment navigation and inbox collaborator picker. Inbox creation uses an additive membership request. Restricted platform and Super Admin membership provisioning to explicit administrators. Updated tests for denied staff writes and retained legacy reads.
- Linked photo input visibility to the usage endpoint and retained server-side rejection. Existing catalogue media and Messenger transport remain in the source.
- Restored the [full upgrade plan](true-agentic-upgrade-plan-by-orion.md) as the tenth Markdown file and verified local document targets. The migration table above records historical locations.
- Keep shared host infrastructure for authentication, inboxes, jobs, integrations, channels and widgets while they share routes and build entry points. A future extraction needs a tested replacement.

## Local execution on Windows

Node 24.15.0, Docker Engine 29.9.3 and Compose 5.7.0 built the production image from the modified checkout. Concurrent compilation and testing interrupted Docker Desktop with exit 139 during asset compilation. Running the build separately succeeded. Keep builds and tests sequential on this host. The launcher selects distinct project subnets to avoid exhausting the default network pool.

The fresh database has all five December 18–19 migrations and 16 tables with forced row security. The runtime role lacks superuser and RLS bypass. A transaction using that role returned one AB-1 row for the owner, zero for the other owner and zero for a temporary legacy membership. The probe rolled back. A separate populated upgrade preserved hidden catalogue data, private costs, variants and zero amounts. The isolated dump restored to a separate database.

Platform onboarding, two Mailpit confirmations and Platform Admin login passed. Signup was disabled again. After restart the accounts page returned three records and AB-1 remained in the first shop. The browser checked a service, variants, custom fields, private and public knowledge, Bangla CSV mapping, three cross-shop denials, inbox settings, disabled photo input, duplicate replay, cancellation, handoff and resume. Unconfigured provider responses limit offline follow-ups. No live provider or Messenger connection was used.
