---
name: release
description: Send unreel to TestFlight beta testers or to the App Store. Use when the user says /release, "send to beta", "TestFlight", "submit to the App Store", "publish a new version" or "upload a build". Args - beta or appstore (required), plus optional install (put the build on the connected iPhone first).
---

# Release unreel

`$ARGUMENTS` is `beta` or `appstore`, optionally with `install`. If neither
`beta` nor `appstore` is given, ask which one.

Everything runs through `scripts/release.sh <command>` from the repo root.
It creates `.venv-asc` on first use. Credentials are in
`Config/AppStoreConnect.env` and `Config/AuthKey_*.p8`, which are git-ignored.
Never print, commit or paste them.

When a command exits with `ACTION NEEDED FROM YOU:` (exit code 3), stop and
pass that message to the user word for word, for example a sign-in to Xcode,
trusting the iPhone, or turning on Developer Mode. Wait for them to say it's
done, then rerun the same command. Never ask for their password or 2FA code.

## Steps

1. **Preflight.** Run `scripts/release.sh preflight`. If there are uncommitted
   changes, list them and ask whether to commit them first: a build is made
   from the working tree, so whatever is there ships. Commit only if they say
   yes, and never push without asking.

2. **Version.**
   - beta: `scripts/release.sh bump --yes` (build number +1).
   - appstore: if the current App Store version is already live or in review
     (`scripts/release.sh status`), ask what the new version should be (suggest
     the next minor, e.g. 1.0 -> 1.1), then `bump --marketing X.Y --yes`.
     Otherwise use `bump --yes`.

3. **Install (only if `install` was given or the user asks).**
   `scripts/release.sh install`. It finds the connected iPhone itself. Ask the
   user to try it, and wait for a go-ahead before uploading.

4. **Upload.** `scripts/release.sh upload` archives a Release build, signs it
   with the Apple Distribution certificate in the login keychain and the
   "unreel App Store" profile (made again via the API if it expired), and
   uploads it with the App Store Connect API key (`xcrun altool`). No Xcode
   sign-in is needed. If macOS shows a keychain prompt for codesign, the user
   enters their Mac password and clicks Always Allow; never type it for them.
   If the certificate is missing, the script stops: with the user's OK,
   create one via the API (POST /v1/certificates, DISTRIBUTION, CSR from a
   key made with openssl), import it into the login keychain, delete the
   temporary key files, then rerun.

5. **Wait.** Run `scripts/release.sh wait` in the background (processing takes
   10 to 20 minutes). Don't poll; you'll be told when it finishes.

6. **Notes.** Write 1 to 3 short sentences on what changed for users, from
   `git log` since the last release. Show them to the user with the next step.

7. **Dry run, then confirm.** Run the command without `--submit` and show the
   user what it will do:
   - beta: `scripts/release.sh beta --notes "..."`
   - appstore: `scripts/release.sh appstore --notes "..."`
   Submitting is visible to Apple and testers and can't be taken back, so
   ask: "Submit build N for beta review / App Review?" Go on only on a yes.

8. **Submit.** Rerun the same command with `--submit`.
   - beta: sets What to Test, adds the build to the external 'Beta' group, and
     sends it to beta review. Apple allows one build per version in beta
     review; if another is waiting, the script says so. Offer to retry later
     (rerun `beta --submit`) or to bump the version.
   - appstore: uses or creates the App Store version, sets What's New (not
     allowed on the first version), adds the copyright if missing, attaches
     the build and submits it. The description, keywords, screenshots, App
     Privacy and reviewer contact carry over. Re-upload screenshots only if
     the user asks. Changing reviewer contact needs all its fields at once.

9. **Report.** Version and build, what was submitted, the TestFlight link
   https://testflight.apple.com/join/6Xw1yKKu for beta, and that Apple emails
   the review result.

## Facts

- App Store Connect app id 6843212866, bundle `sh.shen.unreel`, team
  67K94N9B2N, store name "un-reel" ("unreel" is taken).
- External TestFlight group 'Beta': 76fd0853-97c6-4da3-a3df-192c60a49333.
- Support and privacy pages: https://rt-wang.github.io/unreel/ (GitHub Pages
  from `docs/`).
- `scripts/release.sh status` shows builds, beta review states and App Store
  versions at any time. `scripts/asc.py get|post|patch PATH` reaches any API
  endpoint for anything not covered.
