# Audio Corpus Guidelines

Build and keep a small but representative benchmark set in this folder.

Recommended clips:

- `mic-dictation-clean-01.wav`
- `mic-dictation-noisy-01.wav`
- `meeting-playback-zoom-01.wav`
- `podcast-playback-01.wav`
- `overlap-mic-system-01.wav`
- `accented-english-01.wav`
- `silence-01.wav`

For each clip, keep:

- a raw source file
- a normalized mono 16 kHz WAV
- a `*.reference.txt` transcript
- a short metadata note describing source, accents, and environment

The benchmark CLI is designed to report runtime and segment output against these files.

