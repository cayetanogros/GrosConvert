# GrosConvert

[Español](README.md) · English

<p align="center"><a href="https://cdn.jsdelivr.net/gh/cayetanogros/GrosConvert@main/docs/grosconvert-en.mp4"><img src="docs/img/video-en.jpg" width="820" alt="Watch the GrosConvert video, 50 seconds"></a><br><a href="https://cdn.jsdelivr.net/gh/cayetanogros/GrosConvert@main/docs/grosconvert-en.mp4">▶ Watch the video (50 s)</a></p>

Native image compressor and converter for macOS 13 or later. It converts between JPG, PNG, WebP, HEIC, AVIF and PDF, and reduces file size with a single quality control. Use it in three ways: from the main window, from Finder Quick Actions and from the menu bar. In English and Spanish, following your Mac's language.

**[Download GrosConvert for macOS](https://github.com/cayetanogros/GrosConvert/releases/latest/download/GrosConvert.dmg)** · macOS 13 or later, Mac with Apple silicon (M1 or later)

## Download and install

1. Download [`GrosConvert.dmg`](https://github.com/cayetanogros/GrosConvert/releases/latest/download/GrosConvert.dmg): it is always the latest version. Earlier ones are in [Releases](https://github.com/cayetanogros/GrosConvert/releases).
2. Open it and drag GrosConvert to Applications.
3. Before opening it for the first time, remove the quarantine flag: see [If macOS blocks the app](#if-macos-blocks-the-app).

### If macOS blocks the app

GrosConvert is not signed with an Apple Developer certificate or notarized by Apple. When you download it, the browser
marks it as quarantined and macOS blocks it the first time: it says Apple could not verify the app and offers to move
it to the Trash. The app is not damaged; you only need to remove that flag.

After dragging it to Applications and before opening it, open Terminal (Applications > Utilities), paste this line and
press Return:

```sh
xattr -dr com.apple.quarantine /Applications/GrosConvert.app
```

It now opens with a double click. The command only removes the flag from GrosConvert: it does not turn off Gatekeeper
or change any Mac setting. Repeat it each time you download a new version and, if you keep the app in another folder,
change the path.

Without Terminal: try to open it, close the warning without moving the app to the Trash, and go to System Settings >
Privacy & Security > "Open Anyway".

## How it saves your files

- **Main window:** dropping files saves nothing. You see the estimated size and wait for the button. You choose where the result goes: next to the original, overwriting it, or in another folder.
- **Overwrite is selected each time you open the app.** It replaces your originals and cannot be undone. If the format changes, a new file is created and the original is kept.
- **Menu bar and Quick Actions:** they process right away and always create a copy next to the original.
- **Metadata:** GPS location is always removed. Other metadata is kept.

## Build and test

| What | Command |
|---|---|
| Engine tests (Command Line Tools are enough) | `./Packages/GrosKit/test.sh` |
| Check that the app compiles without Xcode | `./scripts/typecheck-app.sh` |
| Build the app (needs Xcode) | `./scripts/build-dev.sh` (`--run` to open it) |
| Open in Xcode | `xcodegen generate && open GrosConvert.xcodeproj` |

The project structure and technical decisions are documented in the [Spanish README](README.md#estructura).
