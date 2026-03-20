# macOS Notes

## Permissions

Listen needs two macOS permissions:

- Microphone
- Mac audio capture

If you denied either one earlier, open System Settings and re-enable it before testing again.

## What “working” looks like

For a healthy recording on Mac:

- the app starts cleanly
- recording begins without an error banner
- the `Mac audio` status changes to `Hearing audio` when other audio is playing
- stopping the recording saves a transcript note and session exports

## If the other side of a meeting is missing

Check these first:

- the meeting audio is playing through this Mac
- the app's `Mac audio` status is not stuck on `No signal`
- the saved session folder contains `system.wav`

If `Mac audio` never moves to `Hearing audio`, the app is warning you early that the other side is not being captured correctly.
