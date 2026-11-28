<p align="center"><img src="assets/icon.png" width="160" alt="3MF Preview icon"></p>

# 3MF Preview

A lightweight macOS Quick Look extension for `.3mf` 3D-printing files: **Finder thumbnails** and an **interactive 3D preview on Space**, just like macOS does natively for STL.

Works with files from Bambu Studio, OrcaSlicer, PrusaSlicer, MakerWorld, Printables and more.

## Features

- **Space bar → 3D model**: drag to rotate, scroll to zoom.
- **Multi-plate support**: switch plates from the picker at the top (plate names are read from Bambu Studio / OrcaSlicer projects).
- **Filament colors** per object and part.
- **Finder thumbnails** using the preview image embedded in the file.
- **Fast and unobtrusive**: reads the 3MF directly, loads only the plate you are viewing, runs no background process and never modifies your files.
- Works in any folder, including external drives.
- Universal binary (Apple Silicon and Intel), macOS 13 or later.

## Installation

1. Download **`3MF-Preview.zip`** from the [latest release](../../releases/latest).
2. Unzip it and drag **`3MF Preview.app`** into your **Applications** folder.
3. The app is not notarized by Apple, so macOS blocks it on first launch. Open **Terminal** and run:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/3MF Preview.app"
   ```
   Alternatively, try to open the app, then go to **System Settings → Privacy & Security** and click **Open Anyway**.
4. Open **3MF Preview** once so macOS registers the extensions.
5. In **System Settings → General → Login Items & Extensions → Quick Look**, make sure **3MF Preview** is enabled.
6. If Finder does not pick it up right away, run:
   ```bash
   qlmanage -r && qlmanage -r cache && killall Finder
   ```

To update, replace the app in Applications with the new version.

## Limitations

- Bambu multi-color painting (brush-painted colors) is not rendered yet; painted objects show their base filament color.
- Thumbnails require a preview image inside the file. Files exported straight from CAD tools may not include one; opening and saving them in a slicer adds it.

## Uninstall

Delete `3MF Preview.app` from Applications, then run `qlmanage -r`.

## Building from source

Requires Xcode (or the Command Line Tools with Swift 5.9+):

```bash
./build.sh
cp -R "build/3MF Preview.app" /Applications/
```

`build.sh` produces a universal, ad-hoc signed app and packages it as `build/3MF-Preview.zip`.

## Project layout

| File | Purpose |
|---|---|
| `src/ZipThumb.swift` | Minimal ZIP reader and embedded thumbnail lookup |
| `src/ThreeMF.swift` | Parses meshes, components, plates and filament colors |
| `src/ThumbnailProvider.swift` | Finder thumbnail extension |
| `src/PreviewViewController.swift` | Interactive SceneKit preview shown on Space |
| `src/App.swift` | Host app for the extensions |

## License

MIT
