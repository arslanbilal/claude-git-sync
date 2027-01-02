# Contributing

Bug reports and pull requests are welcome, in English or Turkish. For anything larger than a fix, open an issue first
so we can agree on it before you write it. Report security problems privately: see [SECURITY.md](SECURITY.md).

## Build and test

You need macOS 26 and Xcode 26 or later; there is no Xcode project and there are no Swift packages.

```bash
scripts/dev_build.sh                                              # quick debug build in build/dev/
python3 -I scripts/trials/two_macs.py "$(mktemp -d)/t"            # several Macs and one repository
python3 -I scripts/trials/edge_cases.py "$(mktemp -d)/t"          # edge cases, in parallel
python3 -I scripts/trials/edge_cases.py "$(mktemp -d)/t" --one 12 # only the 12th edge case
python3 -I scripts/trials/other_host.py "$(mktemp -d)/t"          # servers other than GitHub
```

The suites run the real app binary against made-up home folders and local repositories; they don't touch your Claude
data or your GitHub account. Their messages are in Turkish: `tamam` means a scenario passed, `TUTMADI` that it failed.
`scripts/release.sh` makes the release build and runs all of them, which is what GitHub does for every pull request.

The account engine in `engine/` is a separate Rust program. You need it only to work on switching accounts; see
[Build from source](README.md#build-from-source).

## Conventions

- **Never lose a conversation.** A sync may replace a transcript with the repository's version, but messages that exist
  on only one side must survive: when both sides went on, the other version becomes a separate session. Other files a
  sync replaces or removes on the Mac go to the app's `trash` folder first.
- **Interface text comes in both languages:** `say("English", "Türkçe")`. The same goes for `README.md` and
  `README.tr.md`; change them together.
- **Changes to syncing come with a scenario** in `scripts/trials/edge_cases.py`. Add it to the end of `SCENARIOS` and
  update the count in both READMEs.
- **No new dependencies.** The app uses only what macOS and Xcode's command line tools provide.
- Commit messages and pull request descriptions are in English. Keep each pull request to one change.

Merging to `main` starts a release, which goes out after the maintainer approves it.
