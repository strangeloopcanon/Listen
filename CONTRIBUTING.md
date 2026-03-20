# Contributing

Thanks for helping improve Listen.

## Before You Open a Pull Request

Run the local checks that match the area you changed.

### Shared logic

```bash
npm test
```

### macOS

```bash
npm run verify:mac
```

### Android

```bash
npm run verify:android
```

## Project Expectations

- keep audio capture native to each platform
- keep transcript/session data compatible with the shared schema
- prefer local-first behavior over cloud-first behavior
- avoid mixing microphone and system audio into one source in the data model

## Repo Hygiene

- do not commit build output, downloaded models, or local SDK files
- use `npm run clean` if you want to reset generated workspace folders
- keep the README and install steps accurate when you change tooling or packaging
