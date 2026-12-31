---
name: release-app
description: Use when publishing a new ChatBox release — cutting a version, building the .app/.dmg, generating the Sparkle appcast and creating the GitHub release. Triggers on "release", "ship a version", "cut a release", "tag a new version", or /release-app.
---

# release-app

Cut a release: build the distributable, generate its signed Sparkle feed, tag
it, publish a GitHub Release with the `.dmg`, then publish the feed. Wraps
`scripts/package.sh`, `scripts/generate-appcast.sh` and `gh`.

## Preflight (verify before doing anything)

1. `git status` — the working tree must be **clean**; the tag and
   `--generate-notes` must point at a real, pushed commit.
2. `git rev-parse --abbrev-ref HEAD` — should be `main`. Warn if not.
3. `git push` any unpushed commits first.
4. `gh auth status` — must be logged in.
5. Sparkle's `fbchat-ed25519` private key must be in the macOS Keychain:
   `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account fbchat-ed25519 -p`
   must print `EGl6LvTF755c3zV2VcyG0spyqsuKxoZl2lrYaasf+p0=` (the
   `SPARKLE_PUBLIC_KEY` in `scripts/package.sh`). Run `swift build -c release`
   first if the tool is missing.
6. `security find-identity -v -p codesigning` must list `mTerm Self-Signed` (or
   `$FBCHAT_SIGN_IDENTITY`). Without it the build is ad-hoc and macOS re-prompts
   for notifications/camera/microphone/Downloads after every update.

## Choose the version

- Increment PATCH of the latest tag (`v0.1.3` → `v0.1.4`) without asking. With
  no tag yet, the first release is `v0.1.0`.
- Refuse to reuse a tag: `git tag -l v<version>` and `gh release view v<version>`
  must both be empty.

## Publish

Build and sign the feed first, so a failure never leaves a dangling tag:

```bash
swift test
./scripts/package.sh <version>          # → build/ChatBox-<version>.dmg
./scripts/generate-appcast.sh <version> # → build/appcast.xml
git tag v<version>
git push origin v<version>
gh release create v<version> build/ChatBox-<version>.dmg --generate-notes
```

After the asset exists, publish the feed:

```bash
cp build/appcast.xml appcast.xml
git add appcast.xml
git commit -m "Update appcast for v<version>"
git push origin main
```

Then verify the release URL, its asset, and that
`https://raw.githubusercontent.com/luanzt/fb-chatbox/main/appcast.xml` has the new
enclosure URL.

## Rules

- Proceed through every step without asking once preflight passes.
- Signed with a stable self-signed identity, **not notarized**. The appcast's
  EdDSA signature is not Apple notarization; don't claim otherwise. A first
  manual install needs right-click ▸ Open.
- If tests, the build, appcast generation or signature verification fail, stop:
  no tag, no release.
- Retry transient failures (network, locks) up to 2 times.
- Never change `BUNDLE_ID` (`dev.luan.fbchat`): the Facebook login and macOS
  grants are keyed by it.

## Rollback (if published by mistake)

```bash
gh release delete v<version> --yes
git push origin :refs/tags/v<version>
git tag -d v<version>
```

If the appcast already points at it, restore the previous `appcast.xml` and push.
