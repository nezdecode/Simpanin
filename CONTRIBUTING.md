# Contributing to Simpanin

Simpanin holds people's ID documents, so some rules here are stricter than in most projects. Please read them before you open a pull request.

## Setup

Install the hooks once per clone, and SwiftLint if you don't have it:

```sh
git config core.hooksPath scripts/hooks
brew install swiftlint
```

Before every commit, the hooks in `scripts/hooks` refuse:

- images and PDFs outside `Fixtures/Synthetic/`, and the private files the repository ignores;
- Swift files that fail swift-format or SwiftLint, or break the app's folder rules (CODING.md, section 1);
- a commit on `main`;
- a string in the app that equals a key of the string catalog, other than an accessibility identifier (name the text by its generated symbol, CODING.md section 4);
- a 16-digit number that isn't a test NIK, in the changes or the message;
- a new Swift file whose header doesn't name you, as Xcode does, or is dated after today (headers use d/M/yy);
- a path into the private notes folder, or a reference to the private specification by name, in a public file or a commit message;
- `unchecked_sendable` switched off for more than one line, or without ` - <reason>`;
- a Release configuration with another bundle id, App Group, Keychain group, name or team, a Debug configuration that shares one of Release's, or an Info.plist or entitlements file that names a group instead of reading the build settings;
- a message that isn't `type(scope): subject` (below), runs past 100 characters, or credits an AI.

Never skip them with `--no-verify`; if one is wrong, fix the check.

After each commit, if graphify is installed and you have built its code graph (`graphify-out/`), the post-commit hook refreshes the graph in the background; otherwise it does nothing. When `git worktree add` makes a new worktree, the post-checkout hook links the private notes into it (`docs`, `AGENTS.md` and `CLAUDE.md`, each when the main worktree has it and git ignores it), and the pre-commit hook refuses those links like the files.

Four scripts run what the hooks can't:

```sh
scripts/test.sh                      # every test on the iOS 27 iPhone 17 simulator
scripts/test.sh --only SimpaninTests # one target, or Target/Class; repeat --only for several
scripts/test.sh --skip SimpaninTests # everything but a target or Target/Class; repeatable, after --only
scripts/install-device.sh            # build, and install on your iPhone only if the build succeeded
scripts/ci-mac.sh <branch>           # the tests of a pushed commit on this Mac, posted to GitHub
scripts/release.sh                   # archive main and, after a y, upload it to TestFlight (the maintainer)
```

`test.sh` fails when no test ran, which `xcodebuild` reports as a success. A UI test still running after 3 minutes fails with its name, without a second try, and after three such, the run stops. Any other test that fails is run once more: if it passes then, the summary names it as flaky, and on GitHub it shows as a warning on the pull request. A run that goes quiet is stopped, naming what was running; if no test's last result was a failure, it runs once more on a freshly booted simulator, and so does a run where `xcodebuild` lost the simulator before any test. On GitHub either shows as a warning too. Without the iOS 27 iPhone 17 simulator, name another with `SIMPANIN_SIMULATOR=<id>`. `install-device.sh` installs the Debug build, Simpanin Dev, which sits beside the App Store app with a vault of its own. It lets Xcode renew a provisioning profile or register your iPhone in your developer account; with several iPhones, name one with `SIMPANIN_DEVICE=<udid>`. Piping a script into `tail` hides its exit status, so check the last lines it prints.

`release.sh` runs on `main`, right after a merge, and only when "App tests (Mac)" passed on exactly that code; after pull requests that changed only docs, the last tested merge before them counts. It builds from a copy of the merge, so nothing else in your folder gets in. The version is the project's `MARKETING_VERSION`; the build number is one more than the last upload's, from the tags on GitHub, so it's never set by hand. It checks the archive's bundle id, team and groups, asks before it uploads, then pushes a tag like `v1.0-1`. A build uploaded any other way needs its tag made by hand, or its number is used again. It signs with the account you're signed in to in Xcode. Submitting a build for review stays in App Store Connect.

## Privacy

- No network code, analytics or crash reporting.
- The only dependency is [swift-crypto](https://github.com/apple/swift-crypto), and only its `Crypto` product. Open an issue before adding anything else.
- Never use real document data, in code, tests, fixtures, logs or issues. Test NIKs start with `00`, a province code no real region has.
- Images and PDFs only go under `Fixtures/Synthetic/`.
- Don't log field values, NIKs, names, keys or file contents. If the app really has to log something that might hold data, use `os.Logger` with `.private`.

## Code

How code is written here (structure, naming, SwiftUI patterns, reuse, tests, style and comments) is in [CODING.md](CODING.md). Read it before your first pull request.

## Commits

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org): `type(scope): subject`, for example `fix(lock): keep the vault locked when the phone locks during the prompt`.

- **Types:** `feat` (something new for the user), `fix` (a bug), `test` (tests only), `refactor` (no change in behaviour), `docs`, `style` (formatting), `build` (project, signing, entitlements), `ci`, `chore`.
- **Scopes:** `vaultcore`, `parsers` (the Parsers target in the VaultCore package), `keychain`, `lock` (the lock engine in `Platform/Lock/`), `features` (anything in `Features/`), `debug`, `app` (anything else in the app target). Older commits use `screens` for what's now `features`. Leave the scope out when a change spans several.
- **Subject:** imperative and lowercase, no full stop. Aim for 72 characters; the hook warns past that and refuses past 100.
- **Body:** say why, when it isn't obvious. Break lines only where you mean a break, like a new paragraph or a separate point. Don't break inside a sentence to keep lines short: GitHub keeps those breaks, and the text turns choppy.
- **Breaking changes:** a change to the on-disk format, a key derivation label, an associated-data string or a Keychain value gets a `!` after the type and a `BREAKING CHANGE:` footer. These need a migration and a fixture test (see Formats in CODING.md).

Keep moves and reformatting in their own commits, separate from changes in behaviour, so each diff is easy to review.

## Branches and pull requests

Don't commit to `main`. Each piece of work gets its own branch, named `type/scope-topic` with the same types and scopes as commits, like `feat/parsers-sim` or `fix/vaultcore-flush`. When a branch holds several kinds of commits, name it after its main purpose. Branches merged before 15 Oct 2026 used `scope/topic`. Keep the small commits on that branch, then open a pull request into `main` that says what changed and which tests you ran; GitHub fills its description from `.github/pull_request_template.md`.

Each pull request runs the hooks' checks, swift-format, SwiftLint and VaultCore's tests on GitHub (`.github/workflows/checks.yml`), and gets one review from Claude when it opens or leaves draft (`review.yml`). The app's tests need the simulator. For the maintainer's pull requests they run on the maintainer's Mac, which posts "App tests (Mac)" on each pushed commit: `scripts/ci-mac.sh` runs `scripts/test.sh` in a fresh worktree on a simulator of its own, "iPhone 17 CI", and the pre-push hook starts it as you push, where `git config simpanin.ciMac true` turns it on. It only tests a commit that a branch on GitHub points at, so a fork's code never runs on the Mac. Until the Mac posts, the pull request shows the status as waiting, so a run that never started is visible; a stopped or broken run shows as an error, failed tests as a failure. Its logs stay in `build/ci`; to test a commit pushed from somewhere else, run `scripts/ci-mac.sh <branch>`. Pull requests from forks run the app's tests on GitHub's macOS image instead, split across three jobs (`app-tests.yml`), and so does every pull request while the repository variable `APP_TESTS_ON_GITHUB` is `true`. A pull request that changes only Markdown at the top level, or the pull request and issue templates, skips the app's tests: the Mac posts "App tests (Mac)" as skipped, and `app-tests.yml` doesn't run. To run the hooks' checks over every commit of a branch, as the pull request will, use `scripts/ci-checks.sh main HEAD`. The checks advise and don't block a merge, so look at them before merging.

Merge with **Create a merge commit**. Don't squash or rebase: notes and reviews refer to commits by their hash, and both of those create new hashes.
