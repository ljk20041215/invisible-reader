# Free Test Distribution

If you only want to send the app to a few testers, you do not need Apple Developer signing yet.

## Build

Run:

```bash
./dist.command
```

It will generate:

- `dist/InvisibleReader.app`
- `dist/InvisibleReader.zip`
- `dist/README.txt`

## Send to testers

Send these two files:

- `InvisibleReader.zip`
- `README.txt`

## What testers need to do

1. Unzip the app.
2. Right-click `InvisibleReader.app`.
3. Choose `Open`.
4. If macOS still blocks it, go to `System Settings -> Privacy & Security` and click `Open Anyway`.

## Limitation

This works for small-scale testing, but it is not the same as a properly signed and notarized release.
