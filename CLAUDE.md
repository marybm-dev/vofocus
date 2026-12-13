# Working on VOFocus

Rules for anyone changing this repository, people and agents alike. Read
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) first for how the parts fit together.

## Docs are part of every change

- A change isn't done until README.md and docs/ say what the code now does. When you
  change a tool, setting, endpoint, default, message or limit, find every place that
  describes it (`git grep`) and update them in the same commit. Stale docs are bugs.
- Each topic has one home; other places link to it rather than repeat it:
  - architecture, the recording flow and terms: docs/ARCHITECTURE.md;
  - the MCP tools' parameters and results: docs/MCP-TOOLS.md;
  - the runner's HTTP API: docs/RUNNER-API.md;
  - VoiceOver's behavior under automation: docs/VOICEOVER-AUTOMATION.md;
  - audio: docs/AUDIO.md;
  - what VOFocus reads, changes, stores and sends: docs/SECURITY-MODEL.md.
- `scripts/check-docs.py` (in CI) fails when a setting, MCP tool or runner endpoint is
  missing from the docs. It can't tell whether what's written is right, so read it.
- Diagrams come from `scripts/diagrams/`. Regenerate them with
  `python3 scripts/architecture-diagram.py docs` and keep each diagram's `DESC` (its
  screen-reader description) true to what it draws.
- Write plainly: short sentences, terms defined at first use, no marketing.

## The security model, every release

docs/SECURITY-MODEL.md is what a company's security review reads. Before every release,
check it against everything since the last tag: each new or changed tool, runner
endpoint, setting the runner changes on a device, file written, permission, command run,
network use, or data sent to the agent must be described there, with how to turn it
off. An undocumented change can block someone's review. This is step 2 of
[docs/RELEASING.md](docs/RELEASING.md); don't skip it.

## Releases

- Semantic versioning: fixes go in patch releases, features in minor releases. Don't
  ship a feature in a fix release.
- Follow docs/RELEASING.md. Test the installed copy from outside the checkout (inside
  it, the CLI prefers the checkout).
- Push and release only when the maintainer has said to.
- Reference issues in commits ("(#12)"). When a release ships, close the issues it fixes
  and comment on the ones it partly addresses (step 7 of docs/RELEASING.md), so the
  milestone always shows what's done.

## Before calling something a VOFocus bug

Reproduce it in at least two apps, one of them the demo app, before changing VOFocus.
What looks like a tool bug is often the app's real behavior. When it is a VOFocus bug,
add a demo-app screen or scenario that shows it, so it stays fixed.

## Devices and the runner

- Never kill the runner (`pkill`, `kill -9`): VoiceOver would stay on. Stop it with
  `runner_stop`, `POST /shutdown`, or TERM to `scripts/runner.sh`.
- Leave a device as you found it: VoiceOver, the Caption Panel, the Navigation Style and
  the volume. Delete screenshots, recordings and audio captured from real devices once
  you're done with them; they can show personal information.
- Don't use a device that isn't yours to test with.

## Privacy

- Run `scripts/check-private-ids.sh` before committing: no real device UDIDs or names,
  in code, tests, docs or commit messages. Use made-up UDIDs starting with `00000000`.
- No personal information, real people's or companies' app names, locations or
  accounts in the repository, issues or release notes.

## Dependencies

VOFocus is built on Apple's frameworks and one Swift package (see README,
Dependencies). Discuss a new dependency in an issue before adding one.
