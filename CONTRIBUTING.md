# Contributing to VOFocus

Thanks for helping. Bug reports, fixes, docs and new demo screens are all welcome.

## Before you start

- **Bugs:** open an issue with the bug form. Say which iOS version, Simulator or device,
  and what VoiceOver said against what you expected.
- **Features and new dependencies:** open an issue first, so we can agree on the shape
  before you write it. VOFocus uses Apple's frameworks and one Swift package; a new
  dependency needs a good reason.
- **Security issues:** don't open a public issue. See [SECURITY.md](SECURITY.md).

## Building and testing

You need Xcode 27 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`). See the [README's requirements](README.md#requirements).

```sh
xcodegen generate                      # the Xcode project, from project.yml
swift test --package-path Host         # unit tests
swift run --package-path Host -c release vofocus demo   # the demo scenarios, on the Simulator
python3 scripts/mcp_smoke.py           # the MCP tools, end to end
scripts/check-docs.py                  # docs mention every setting, tool and endpoint
scripts/check-private-ids.sh           # no real device identifiers
```

`vofocus demo --device <UDID>` and `VOFOCUS_DEVICE=<UDID> python3 scripts/mcp_smoke.py`
run the same checks on a device. Say in your pull request where you ran them. A
maintainer runs them on a device before a release if you can't.

## Rules for changes

[CLAUDE.md](CLAUDE.md) has the project's rules, for people and agents alike. In short:

- **Docs are part of the change.** Update README.md and `docs/` in the same pull
  request. Each topic has one home, listed in CLAUDE.md.
- **Security model.** If your change adds or changes what VOFocus reads, changes,
  stores or sends (a tool, endpoint, setting, file, permission or command), describe it
  in [docs/SECURITY-MODEL.md](docs/SECURITY-MODEL.md).
- **Before calling something a VOFocus bug,** reproduce it in two apps, one of them the
  demo app. When it is one, add a demo screen or scenario that fails without your fix.
- **Privacy.** No real device identifiers or names, personal information, accounts or
  locations, in code, tests, docs, issues or commit messages. Use made-up UDIDs
  starting with `00000000`.
- **Describe apps, don't name them,** in code, tests, docs and commit messages: "a
  shopping app's results list", not the app's name, even if it's yours. In an issue or
  pull request description, naming your own app is up to you.
- **Write it yourself.** Write demo screens, scenarios, examples and docs from scratch.
  Don't copy code, wording, labels or screens from other projects, sample apps
  included. Common UI patterns, such as a star rating or a toggle, are fine.
- **Write plainly:** short sentences, terms defined at first use, no marketing.

## Signing off your commits (DCO)

VOFocus uses the [Developer Certificate of Origin](https://developercertificate.org)
(DCO). By adding a `Signed-off-by` line to a commit, you certify that you wrote the
change, or otherwise have the right to submit it under the project's license. There's
nothing else to sign.

Add the line with `git commit -s`. It uses your Git name and email:

```
Signed-off-by: Your Name <you@example.com>
```

A GitHub no-reply address (`<id>+<username>@users.noreply.github.com`) works if you'd
rather not publish your email. Every commit in a pull request needs the line; a check
fails without it. To sign off commits you've already made, run
`git rebase --signoff main` and push again with `--force-with-lease`.

## License

VOFocus is under the [Apache License 2.0](LICENSE). As section 5 of the license says,
what you contribute is licensed under the same terms. You keep the copyright on your
contribution.
