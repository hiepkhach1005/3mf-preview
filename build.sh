#!/bin/bash
set -e
cd "$(dirname "$0")"
OUT=build/"3MF Preview.app"; ID=local.threemfpreview; MIN=13.0
rm -rf build; mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/PlugIns"
UTIS='<string>com.shapr3d.3d-manufacturing.3mf</string><string>local.threemfpreview.3mf</string><string>com.bambulab.3mf</string><string>com.prusa3d.3mf</string>'

cat > ent.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.app-sandbox</key><true/><key>com.apple.security.files.user-selected.read-only</key><true/></dict></plist>
P

# Build a universal (Apple Silicon + Intel) binary: sc <output> <swiftc args...>
sc() { local o=$1; shift
  for a in arm64 x86_64; do swiftc -O -target $a-apple-macos$MIN "$@" -o "$o.$a"; done
  lipo -create "$o.arm64" "$o.x86_64" -o "$o"; rm "$o.arm64" "$o.x86_64"; }

mkext() { # name module point principal extraAttrs sources...
  local N=$1 MOD=$2 PT=$3 CLS=$4 ATTR=$5; shift 5
  local X="$OUT/Contents/PlugIns/$N.appex"
  mkdir -p "$X/Contents/MacOS"
  sc "$X/Contents/MacOS/$N" -module-name $MOD -application-extension \
    -Xlinker -e -Xlinker _NSExtensionMain "$@" src/ZipThumb.swift
  cat > "$X/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID.$N</string>
<key>CFBundleExecutable</key><string>$N</string>
<key>CFBundleName</key><string>$N</string>
<key>CFBundleDisplayName</key><string>3MF Preview</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>$MIN</string>
<key>NSExtension</key><dict>
 <key>NSExtensionPointIdentifier</key><string>$PT</string>
 <key>NSExtensionPrincipalClass</key><string>$MOD.$CLS</string>
 <key>NSExtensionAttributes</key><dict><key>QLSupportedContentTypes</key><array>$UTIS</array>$ATTR</dict>
</dict></dict></plist>
P
  codesign -f -s - --entitlements ent.plist "$X"
}

mkext Thumbnail ThumbExt com.apple.quicklook.thumbnail ThumbnailProvider \
  '<key>QLThumbnailMinimumDimension</key><integer>0</integer>' src/ThumbnailProvider.swift
mkext Preview PreviewExt com.apple.quicklook.preview PreviewProvider \
  '<key>QLIsDataBasedPreview</key><true/>' src/PreviewProvider.swift

sc "$OUT/Contents/MacOS/3MFPreview" src/App.swift
cat > "$OUT/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleExecutable</key><string>3MFPreview</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>3MF Preview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>$MIN</string>
<key>UTImportedTypeDeclarations</key><array><dict>
 <key>UTTypeIdentifier</key><string>local.threemfpreview.3mf</string>
 <key>UTTypeDescription</key><string>3D Manufacturing Format</string>
 <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.zip-archive</string></array>
 <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>3mf</string></array></dict>
</dict></array>
</dict></plist>
P
mkdir -p "$OUT/Contents/Resources"; cp src/AppIcon.icns "$OUT/Contents/Resources/"
codesign -f -s - --entitlements ent.plist "$OUT"
rm -f ent.plist
(cd build && ditto -c -k --keepParent "3MF Preview.app" 3MF-Preview.zip)
echo "Built: $OUT and build/3MF-Preview.zip"
