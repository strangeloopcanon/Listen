# Release Checklist

Use this before publishing a real Mac release of Listen.

## Repo and Docs

- confirm the README still matches the actual install flow
- confirm `CONTRIBUTING.md` still matches the current checks
- confirm the app name, bundle identifier, and version are correct

## Local Verification

- run `npm test`
- run `npm run verify:mac`
- run `npm run install:mac`
- record one short real session and confirm both microphone and Mac audio are captured when expected

## macOS Release Prep

- replace ad-hoc signing with your real Apple Developer signing identity
- sign the app with the real bundle identifier
- notarize the app with Apple
- staple the notarization ticket to the final app
- test the notarized app on a Mac that has never seen the project before

## Release Packaging

- choose whether you are shipping a `.zip` or `.dmg`
- upload the release artifact to GitHub Releases
- include version notes that clearly say the Mac app is the primary supported target
- call out that Android is still behind the Mac app in readiness

## Before You Announce It

- verify the download opens cleanly on another Mac
- verify the permission prompts are understandable
- verify the first saved session includes a transcript note and raw audio files
