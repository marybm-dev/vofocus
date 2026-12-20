# Releasing

VOFocus ships through a Homebrew tap: `brew install marybm-dev/tap/vofocus`. The
formula's source is [packaging/homebrew/vofocus.rb](../packaging/homebrew/vofocus.rb).
It runs `scripts/install.sh`, so check a release locally with that script first. Each
release also gets a [bottle](#bottles), a prebuilt install that Apple Silicon Macs with
macOS 27 or later download instead of building.

In the steps below, `X.Y.Z` is the new version and `vX.Y.Z` its tag.

## When to release

A release takes about an hour of checks, plus the bottle and the tap, so don't release
every change on its own. `main` stays releasable (CI runs on every push), and changes
collect there until there's a reason to ship:

- **Features** go out in a minor release when a useful batch is done, such as part of
  a milestone, or every couple of weeks if anything changed.
- **Fixes** go out in a patch release when the bug affects someone. Otherwise a fix
  waits for the next minor release.
- **A fix that can't wait while `main` has unreleased features:** branch from the last
  tag (`git switch -c release/X.Y.x vX.Y.Z`), cherry-pick the fix, and release
  `X.Y.Z+1` from that branch with the steps below. Then delete the branch; the fix is
  already on `main`. This keeps fixes and features in separate releases without a
  long-lived release branch.

## Which checks a release needs

Step 3 depends on what changed since the last release (`git log vX.Y.Z..main`):

| Changed | Checks |
|---|---|
| Anything | The install from `/tmp`, the demo scenarios and the smoke test (about 15 minutes, unattended), then the bottle and brew checks of steps 5 and 6 |
| The runner, the MCP server's or CLI's behavior, or recording | Also the five flake runs (about 45 minutes) |
| Device code (installing, signing, broadcast, volume, device speech), or a minor release | Also the demo scenarios and the smoke test on an iPhone and an iPad, which need someone to unlock them |

Docs, tool descriptions and demo screens alone need only the first row.

## Each release

1. Set the version to `X.Y.Z` in every place it appears:
   - `Host/Sources/VOFocusKit/Installation.swift` (`Installation.version`).
     `vofocus --version`, the MCP server's `serverInfo` and the formula's test all use
     it, and the tag must match it.
   - `project.yml`, `MARKETING_VERSION`, twice: the demo app and the broadcast
     extension.

   The formula's `url` and `sha256` change later, in steps 5 and 6, once the tag
   exists.
2. Check [SECURITY-MODEL.md](SECURITY-MODEL.md) against everything since the last
   release: each new tool, runner endpoint, setting the runner changes, file written,
   permission, command, or data sent to the agent must be described there, with how
   to turn it off. A company's security review reads that file, so an undocumented
   change can block it.
3. Check an install from a clean folder, outside the checkout. Run it from `/tmp`:
   inside a checkout, the CLI uses the checkout's files instead of the installed ones,
   so it wouldn't test the install.

   ```sh
   scripts/install.sh /tmp/vofocus-check
   cd /tmp && /tmp/vofocus-check/bin/vofocus --version && /tmp/vofocus-check/bin/vofocus setup
   /tmp/vofocus-check/bin/vofocus demo nonexistent   # lists the installed demo scenarios
   ```

   For an end-to-end check, run the demo scenarios and the smoke test against the
   install: `cd /tmp && /tmp/vofocus-check/bin/vofocus demo` (on the Simulator:
   `19 passed, 0 failed, 2 skipped`), and
   `VOFOCUS_MCP=/tmp/vofocus-check/bin/vofocus-mcp scripts/mcp_smoke.py`. Run the smoke
   test once more with `VOFOCUS_RECORDING=1`: only then does it check the screen
   recording and what was heard (it lists the sounds it found, without failing on
   them).

   If [the table above](#which-checks-a-release-needs) calls for it, measure chance
   failures: `scripts/flake.py 5` runs the smoke test five times
   (about 45 minutes on the Simulator) and counts each check's failures; on a device,
   set `VOFOCUS_DEVICE`. Compare with the known ones in
   [VOICEOVER-AUTOMATION.md](VOICEOVER-AUTOMATION.md#simulator-vs-device): a check
   that newly fails some of the time is a bug to find before releasing.
4. Commit, tag and push the tag: `git tag vX.Y.Z && git push origin vX.Y.Z`. Then
   create the GitHub release from the tag and publish it (not as a draft): publishing
   starts the Bottle workflow, which builds the [bottle](#bottles).
5. Wait for the Bottle workflow (`gh run watch`, or Actions → Bottle). It builds and
   tests the bottle, uploads it to the release, and checks that the formula installs
   it. Meanwhile, get the source archive's checksum yourself; the workflow's formula
   must have the same one:

   ```sh
   curl -sL https://github.com/marybm-dev/vofocus/archive/refs/tags/vX.Y.Z.tar.gz | shasum -a 256
   ```

   If the workflow fails, fix the cause and run it again by hand (Actions → Bottle →
   Run workflow, with the tag `vX.Y.Z`). A failed run uploads Homebrew's build logs as
   the `homebrew-logs` artifact. If a new Xcode on the runner image is the cause, name
   the previous one in the run's `xcode` input, such as
   `/Applications/Xcode_27.2.app`: by default the workflow uses the newest Xcode 27. To release without a bottle instead: in
   `packaging/homebrew/vofocus.rb`, set `url` and `sha256` by hand, delete the
   `bottle do` block, commit it, and go on with step 6.2. The formula then builds
   from source, as it did before bottles.
6. Update the formula:
   1. Download the finished formula from the workflow run. Its `url`, `sha256` and
      `bottle do` block are set for `vX.Y.Z`:

      ```sh
      gh run download --repo marybm-dev/vofocus --name vofocus-formula --dir /tmp/vofocus-formula
      diff packaging/homebrew/vofocus.rb /tmp/vofocus-formula/vofocus.rb
      ```

      The diff must show only the `url`, the `sha256` (the one from step 5) and the
      `bottle do` block. Copy it to `packaging/homebrew/vofocus.rb` and commit it
      (`Formula: X.Y.Z`).
   2. Copy that file to the tap repository (`marybm-dev/homebrew-tap`) as
      `Formula/vofocus.rb`, and check that its `url` names `vX.Y.Z` and its `sha256`
      matches step 5.
   3. Push the tap, then check the install. On an Apple Silicon Mac with macOS 27 or
      later, `brew install` should say "Pouring vofocus--X.Y.Z…" and take seconds. The
      last line checks the build from source that other Macs get:

      ```sh
      brew update && brew upgrade marybm-dev/tap/vofocus   # or brew install
      brew test vofocus && brew audit --strict vofocus
      brew reinstall --build-from-source marybm-dev/tap/vofocus && brew test vofocus
      ```

7. Update the issues: close each issue the release fixes with a comment linking the
   release ("Fixed in vX.Y.Z: <release URL>"), and comment on issues it only partly
   addresses with what's done and what's left. Check the milestone's open issues match
   what's still to do.

## Bottles

A bottle is Homebrew's name for a prebuilt install: a `.tar.gz` of what
`scripts/install.sh` puts in the formula's prefix (`vofocus`, `vofocus-mcp` and
`share/vofocus`). With one, `brew install` downloads it instead of building VOFocus
with Swift and XcodeGen, and doesn't install XcodeGen, which is only needed to build.

- **Which Macs:** Apple Silicon with macOS 27 or later. The bottle is built on GitHub's
  `xcode-27` runner image (macOS 27, Apple Silicon), so its tag is
  `arm64_golden_gate`, and Homebrew also uses it on later macOS versions. Other Macs
  (macOS 26 with Xcode 27, or Intel) build from source, as before.
- **Xcode is still needed:** `depends_on xcode: "27.0"` in the formula is a runtime
  requirement, which Homebrew checks for bottles too. The runner is built with Xcode
  on first use, however VOFocus was installed.
- **Where it lives:** the bottle is a file on this repository's `vX.Y.Z` GitHub
  release. The formula's `bottle do` block names that release (`root_url`) and the
  bottle's SHA-256, and Homebrew refuses a download that doesn't match it.
- **How it's built:** by [.github/workflows/bottle.yml](../.github/workflows/bottle.yml)
  when a release is published, or by hand with a tag. It takes
  `packaging/homebrew/vofocus.rb` from the tag, sets its `url` and `sha256` to the
  tag's source archive, and runs `brew install --build-bottle`, `brew test` and
  `brew bottle --json --root-url=…`. It uploads the bottle to the release, writes the
  `bottle do` block with `brew bottle --merge --write`, reinstalls from the bottle to
  check it, and uploads the finished formula as the `vofocus-formula` artifact. It
  pushes nothing: copying the formula to the tap stays step 6.
- **Why here and not in the tap:** the tag, the release and the formula's source are
  all in this repository, so the workflow's own token can upload the bottle. A
  workflow in the tap would need a stored token with write access to this repository.
  The tap needs no changes besides the formula.

A release event runs the workflow file from the tagged commit, so the workflow only
starts for tags that include `bottle.yml`. homebrew-core only accepts projects with a
following, so stay in the tap until then.

### Trying it the first time

1. With `bottle.yml` on `main`, run it by hand for the latest release (Actions →
   Bottle → Run workflow, tag `vX.Y.Z`). It adds a bottle to that release and makes the
   `vofocus-formula` artifact; it changes nothing else.
2. Install from that formula through a scratch tap, so the real tap stays as it is:

   ```sh
   gh run download --repo marybm-dev/vofocus --name vofocus-formula --dir /tmp/vofocus-formula
   brew tap-new --no-git local/vofocus-try
   cp /tmp/vofocus-formula/vofocus.rb "$(brew --repository local/vofocus-try)/Formula/"
   brew uninstall vofocus
   brew install local/vofocus-try/vofocus     # should say "Pouring vofocus--X.Y.Z…"
   brew test local/vofocus-try/vofocus
   cd /tmp && vofocus --version && vofocus setup
   brew uninstall vofocus && brew untap local/vofocus-try
   brew install marybm-dev/tap/vofocus
   ```

3. If that works, ship the bottle with steps 6.1 to 6.3, using that formula.
