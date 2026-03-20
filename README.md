# Listen

Listen is a local-first transcript recorder for macOS first and Android second.

Today, the main usable target is the Mac app:

- it records your microphone and your Mac's playback audio as separate tracks
- it transcribes locally with `whisper.cpp`
- it saves a readable Markdown note plus text, JSON, SRT, and VTT exports
- it keeps everything on-device by default

Android is included as an early scaffold, but the Mac app is the path that is ready to try first.

## What You Get

- a native macOS app with local session storage
- a shared transcript/session schema and export pipeline
- a native `whisper.cpp` wrapper and command-line transcription tool
- model download helpers
- packaging scripts that build and install a Finder-openable `Listen.app`

## Repo Layout

```text
/apps/mac               macOS app
/apps/android           Android scaffold
/native/asr             whisper.cpp wrapper + CLI
/shared/schema          session schema, transcript merge logic, exports
/shared/postprocess     transcript-only post-processing helpers
/cloud/provider         optional summary provider entrypoints
/tools                  verification, packaging, model, and install scripts
/testdata/audio-corpus  benchmark corpus guidance
```

## Requirements

### macOS

- macOS 14.2 or newer
- Xcode Command Line Tools or full Xcode
- Node.js 22+
- CMake

### Android

- Android Studio or the Android SDK command-line tools
- Java 17+
- a connected Android device for on-device testing

## Quick Start

### 1. Verify the Mac setup

```bash
npm run verify:mac
```

This checks the local Mac toolchain, runs the shared tests, builds the native transcription tool, and runs the Mac diagnostics.

### 2. Install the Mac app

```bash
npm run install:mac
```

That builds a fresh `/Applications/Listen.app`, bundles the local transcription tool and model, and opens the app.

### 3. First run on Mac

On first use, macOS will ask for:

- microphone access
- Mac audio capture permission

Once granted, you can:

1. start a recording
2. speak into your mic and play meeting or system audio
3. stop the recording
4. open the saved transcript note from the app

Saved sessions live in:

```text
~/Library/Application Support/Listen/sessions/<session-id>/
```

Each session writes:

- `session.json`
- `transcript.md`
- `listen-<timestamp>.md`
- `transcript.txt`
- `transcript.json`
- `transcript.srt`
- `transcript.vtt`
- raw `mic.wav` and `system.wav` tracks when captured

## Common Commands

```bash
npm test
npm run models:list
npm run doctor:mac
npm run verify:mac
npm run install:mac
npm run run:mac
```

### Packaging a Mac app without installing it

```bash
npm run package:mac -- /some/output/folder
```

### Android

```bash
npm run doctor:android
npm run verify:android
npm run build:android
npm run install:android
```

The Android project is not at the same level of finish as the Mac app yet. Start with macOS first.

## Model Management

List models:

```bash
npm run models:list
```

Download the default Mac model:

```bash
npm run models:download -- ggml-small.en models
```

You can also point the app at a different local model with `LISTEN_MODEL_PATH`.

## Privacy

- audio stays on-device by default
- transcripts stay on-device by default
- cloud work is transcript-only and opt-in
- there is no always-on audio upload path wired into the app

## Development Notes

- The Mac app is the primary product surface right now.
- The Android app is still a follow-on target.
- The repo includes `npm run clean` to remove generated build folders and temp workspace files.
- Extra Mac notes live in [docs/macos.md](./docs/macos.md).
- Release prep notes live in [docs/release-checklist.md](./docs/release-checklist.md).

## Contributing

See [CONTRIBUTING.md](./CONTRIBUTING.md).

## License

This repository is released under the MIT License. See [LICENSE](./LICENSE).
