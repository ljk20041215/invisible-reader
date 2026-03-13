# Invisible Reader

Invisible Reader is a macOS local novel reader focused on a low-visibility reading experience.

It uses a right-edge hot zone to show a transparent floating reading window, supports local `txt` and `epub` files, and keeps reading progress on device.

## Current Status

The main reading flow is working:

- import local `txt` and `epub` books
- switch and delete books inside the transparent reader window
- paged reading
- chapter directory and search
- image rendering for `epub`
- persistent reading progress and page cache

## Requirements

- macOS 13+
- Xcode 15+ or Swift toolchain with macOS SDK

## Run Locally

Open `Package.swift` in Xcode and run the app.

Or use the helper script:

```bash
./run.command
```

## Build a Shareable Test App

Use:

```bash
./dist.command
```

This generates:

- `dist/InvisibleReader.app`
- `dist/InvisibleReader.zip`
- `dist/README.txt`

See [docs/FREE_TEST_DISTRIBUTION.md](docs/FREE_TEST_DISTRIBUTION.md) and [docs/DISTRIBUTION.md](docs/DISTRIBUTION.md) for details.

## Project Structure

- [Sources/InvisibleReaderApp](Sources/InvisibleReaderApp): application source
- [docs](docs): product and technical notes
- [packaging](packaging): app bundle metadata for distribution

## Notes

- The current shareable build uses ad-hoc signing for testing only.
- Proper public distribution on macOS still needs Apple Developer signing and notarization.
