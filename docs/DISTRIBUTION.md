# Distribution

## Build a shareable app

Run:

```bash
./dist.command
```

This produces:

- `dist/InvisibleReader.app`
- `dist/InvisibleReader.zip`

The build script:

- builds the release executable
- wraps it in a macOS `.app` bundle
- applies ad-hoc signing so the bundle is structurally valid
- creates a `.zip` you can send to other people

## Important limitation

`ad-hoc` signing is enough for local packaging, but it is not the same as Apple Developer signing and notarization.

On another Mac, especially when the app was downloaded from the internet, Gatekeeper may block launch or show a warning.

For smooth distribution to other people, the final release process should be:

1. Sign the app with an Apple Developer ID certificate.
2. Notarize the app with Apple.
3. Distribute the notarized `.zip` or `.dmg`.

Without notarization, users may need to right-click the app and choose `Open` the first time.
