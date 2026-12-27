# WebRTC for Ducko

Builds [Google's WebRTC](https://webrtc.googlesource.com/src) for macOS on Apple Silicon, unmodified, for [Ducko](https://github.com/ducko-im/ducko). This is a build recipe, not a fork.

`versions.env` pins the WebRTC commit and the Xcode version. The build tools and all dependencies follow from that commit's `DEPS`.

## Use a release

Each [release](https://github.com/ducko-im/webrtc-build/releases) has the framework, its debug symbols and `checksums.txt`. For SwiftPM:

```swift
.binaryTarget(
    name: "WebRTC",
    url: "https://github.com/ducko-im/webrtc-build/releases/download/<version>/WebRTC.xcframework.zip",
    checksum: "<SHA-256 from checksums.txt>"
)
```

Check that this repository's workflow built a file:

```
gh attestation verify WebRTC.xcframework.zip --repo ducko-im/webrtc-build
```

## Make a release

1. Update `versions.env`. The [Chromium dashboard](https://chromiumdash.appspot.com/branches) lists each milestone's WebRTC branch. When the branch is new, set `XCODE_VERSION` to the Xcode its build files support.
2. Push to `main`, then run a build that publishes nothing: `gh workflow run release.yml -f version=<version>`
3. Publish: `gh workflow run release.yml -f version=<version> -f dry_run=false`

Versions are `<milestone>.0.<build>`. A newer commit of the same milestone raises the last number. Published releases can't be changed.

To build locally, run `DEVELOPER_DIR=<path to that Xcode>/Contents/Developer ./build.sh`. The results are in `dist/`.

## License

The build scripts are under the BSD 3-Clause license in `LICENSE`. They are based on those of [stasel/WebRTC](https://github.com/stasel/WebRTC). WebRTC has its own license, which is included in the framework's archive.
