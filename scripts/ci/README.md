# CI workflow (stored here, not in `.github/workflows`)

`ios-build.yml` is the GitHub Actions workflow that compiles the iOS app target on
a macOS runner.

It lives in `scripts/ci/` rather than `.github/workflows/` because the GitHub token
available to this workspace has scopes `gist, read:org, repo` — **not** `workflow`.
GitHub rejects any push that creates or updates a file under `.github/workflows/`
without that scope, so the workflow cannot be committed directly.

## What it does

- `core` job — builds and tests the protocol core on Linux.
- `ios` job — builds the app target for the iOS Simulator on `macos-15`, with code
  signing disabled, so no Apple Developer account is needed. It also checks that the
  committed `App/OpenClawLAN.xcodeproj` matches `scripts/generate-xcodeproj.py`.

The `ios` job is what verifies the SwiftUI code, which cannot be compiled on Linux
because Apple ships the iOS SDK only with Xcode.

## How to activate it

After granting the token the `workflow` scope, copy the file into place and push:

```bash
cp scripts/ci/ios-build.yml .github/workflows/ios-build.yml
git add .github/workflows/ios-build.yml
git commit -m "ci: enable the iOS build workflow"
git push
```

To grant the scope to the GitHub CLI on this machine:

```bash
gh auth refresh -h github.com -s workflow
```

That command opens a browser for authorization, so it has to be run by someone at
the machine or through a forwarded URL.
