# Releasing Felan for Mac

This is the plan for shipping Felan as a download that opens on any Mac
without a Gatekeeper warning. None of it is automated yet. Today
`scripts/bundle.sh release` builds `build/Felan.app` for Apple silicon with an
ad-hoc signature, which only runs on the Mac that built it.

## What a user needs

- macOS 26 or later.
- [Felan Code](https://github.com/felan-ai/felan) installed, because the app
  runs `felan` for the daemon, sessions and voice. Without it the app shows
  its setup screen. Say this on the release page and in the cask description,
  because a Homebrew cask can't depend on an npm package.

## One-time setup

1. **Developer ID Application certificate.** It needs a paid Apple Developer
   Program membership, and only the team's Account Holder can create it, in
   Certificates, Identifiers & Profiles or in Xcode under Settings, Accounts,
   Manage Certificates. An "Apple Development" certificate is not enough:
   Gatekeeper rejects apps signed with it on other Macs.
2. **Notarization credentials.** Create an App Store Connect API key with the
   Developer role, or an app-specific password for the Apple Account, then store
   them in the keychain:

   ```bash
   xcrun notarytool store-credentials felan-notary \
     --key AuthKey_XXXX.p8 --key-id XXXX --issuer <issuer-id>
   ```

3. **Architecture.** Decide between a universal binary
   (`swift build --arch arm64 --arch x86_64`), which also covers Intel Macs
   that run macOS 26, and an Apple silicon only release that says so.

## Changes before the first release

- `scripts/bundle.sh`: pass `--timestamp` to `codesign`. Notarization rejects
  signatures without a secure timestamp.
- Version: set `CFBundleShortVersionString` from the git tag and
  `CFBundleVersion` from a build number that only increases, instead of the
  fixed `0.1.0` and `1` in `Resources/Info.plist`.
- `scripts/release.sh`, which:
  1. refuses to run on a dirty tree or without a `v*` tag on `HEAD`;
  2. runs `swift test`;
  3. builds the release bundle and signs it with
     `FELAN_SIGN_IDENTITY="Developer ID Application: …"`;
  4. packs `Felan.app` into `build/Felan-<version>.dmg` with an Applications
     link (`hdiutil create -format UDZO`) and signs the DMG;
  5. runs `xcrun notarytool submit build/Felan-<version>.dmg --keychain-profile felan-notary --wait`;
  6. runs `xcrun stapler staple` on the DMG;
  7. runs `spctl -a -vv -t open --context context:primary-signature` on the DMG
     and `spctl -a -vv` on the app inside it, and fails unless both report
     `source=Notarized Developer ID`.

## Each release

1. Update the version, commit with `chore: release vX.Y.Z`, and tag `vX.Y.Z`.
2. Run `scripts/release.sh`.
3. Test the DMG on a Mac or user account that never ran a development build:
   - it opens without a warning;
   - the microphone, Accessibility and notification prompts appear;
   - sessions load;
   - a call starts.
4. Push the tag and create a GitHub Release with the DMG and its SHA-256.
5. Update the Homebrew cask with the new version and SHA-256.

## Homebrew cask

The cask downloads the DMG from the GitHub Release. Start in a tap that we
own, such as `felan-ai/homebrew-tap`, because the main Homebrew cask
repository requires a project with some public use. The cask needs
`depends_on macos: ">= :tahoe"` and a `caveats` line that points to Felan
Code.

## Updates

The app has no updater. Until it gets one, users update with
`brew upgrade --cask felan` or by downloading again. Sparkle is the usual
choice for direct downloads. It needs an EdDSA signing key and an appcast
feed, such as a file on the GitHub Releases page or on GitHub Pages.

## CI later

Release from a local Mac first. A GitHub Actions release job needs:

- a runner with Xcode 27 and the macOS 26 SDK (the `felan` repository's
  workflows use `macos-15`, which can't build this package);
- the Developer ID certificate as a base64 `.p12` secret, imported into a
  temporary keychain;
- the notarization API key as a secret.

## Before tagging v0.1.0

- [ ] Developer ID certificate and notarization credentials exist.
- [ ] Architecture chosen.
- [ ] `--timestamp`, version from the tag, and `scripts/release.sh` added.
- [ ] CPU checked during a voice call with the panel closed and open.
- [ ] Clean-machine test passed.
