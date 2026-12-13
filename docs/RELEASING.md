# Releasing

VOFocus ships through a Homebrew tap: `brew install marybm-dev/tap/vofocus`. The
formula's source is [packaging/homebrew/vofocus.rb](../packaging/homebrew/vofocus.rb).
It runs `scripts/install.sh`, so check a release locally with that script first.

In the steps below, `X.Y.Z` is the new version and `vX.Y.Z` its tag.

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
   `17 passed, 0 failed, 2 skipped`), and
   `VOFOCUS_MCP=/tmp/vofocus-check/bin/vofocus-mcp scripts/mcp_smoke.py`.
4. Commit, tag and push the tag: `git tag vX.Y.Z && git push origin vX.Y.Z`. Then
   create the GitHub release from the tag.
5. Get the source archive's checksum:

   ```sh
   curl -sL https://github.com/marybm-dev/vofocus/archive/refs/tags/vX.Y.Z.tar.gz | shasum -a 256
   ```

6. Update the formula:
   1. In `packaging/homebrew/vofocus.rb`, set `url` to the `vX.Y.Z` archive and
      `sha256` to the checksum from step 5, and commit it (`Formula: X.Y.Z`).
   2. Copy that file to the tap repository (`marybm-dev/homebrew-tap`) as
      `Formula/vofocus.rb`, and check that its `url` names `vX.Y.Z` and its `sha256`
      matches step 5.
   3. Push the tap, then check the install:

      ```sh
      brew install --build-from-source marybm-dev/tap/vofocus
      brew test vofocus && brew audit --strict vofocus
      ```

7. Update the issues: close each issue the release fixes with a comment linking the
   release ("Fixed in vX.Y.Z: <release URL>"), and comment on issues it only partly
   addresses with what's done and what's left. Check the milestone's open issues match
   what's still to do.

## Not done yet: bottles

- Build bottles (prebuilt binaries) in a GitHub Actions workflow on each tag, so
  installs skip the Swift build. homebrew-core only accepts projects with a following,
  so stay in the tap until then.
