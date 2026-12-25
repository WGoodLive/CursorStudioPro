#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="CursorStudioPro"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

# Ensure bundled themes exist
if [[ ! -f "$ROOT_DIR/Resources/Themes/01-bibata-modern-ice.cape" ]]; then
    "$ROOT_DIR/scripts/install_popular_themes.sh"
fi

echo "🔨 Compiling CursorStudioApp (Release)..."
swift build -c release --product CursorStudioApp
BIN_PATH="$(swift build -c release --show-bin-path)/CursorStudioApp"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR/Themes"

cp "$BIN_PATH" "$MACOS_DIR/CursorStudioApp"
chmod +x "$MACOS_DIR/CursorStudioApp"
cp -f "$ROOT_DIR/Resources/Themes/"*.cape "$RESOURCES_DIR/Themes/"

# Generate native vector AppIcon.icns via CoreGraphics + /usr/bin/iconutil
ICONSET_DIR="$ROOT_DIR/dist/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" << 'EOF'
import AppKit
import CoreGraphics
import Foundation

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in specs {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: px * 4,
        bitsPerPixel: 32
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px)
    let inset = s * 0.08
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: s * 0.22, cornerHeight: s * 0.22, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    let colors = [
        NSColor(srgbRed: 0.08, green: 0.12, blue: 0.24, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.14, green: 0.44, blue: 0.88, alpha: 1.0).cgColor
    ] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])
    ctx.restoreGState()

    // Glowing Cursor Pro Squircle Halo
    let haloR = s * 0.27
    let haloRect = CGRect(x: s * 0.5 - haloR, y: s * 0.5 - haloR, width: haloR * 2, height: haloR * 2)
    let haloPath = CGPath(roundedRect: haloRect, cornerWidth: haloR * 0.55, cornerHeight: haloR * 0.55, transform: nil)
    ctx.addPath(haloPath)
    ctx.setStrokeColor(NSColor(srgbRed: 0.28, green: 0.86, blue: 1.0, alpha: 0.92).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.038))
    ctx.strokePath()

    // Crisp Pointer Arrow
    let arrow = CGMutablePath()
    arrow.move(to: CGPoint(x: s * 0.37, y: s * 0.72))
    arrow.addLine(to: CGPoint(x: s * 0.37, y: s * 0.28))
    arrow.addLine(to: CGPoint(x: s * 0.49, y: s * 0.39))
    arrow.addLine(to: CGPoint(x: s * 0.58, y: s * 0.24))
    arrow.addLine(to: CGPoint(x: s * 0.65, y: s * 0.28))
    arrow.addLine(to: CGPoint(x: s * 0.56, y: s * 0.43))
    arrow.addLine(to: CGPoint(x: s * 0.70, y: s * 0.45))
    arrow.closeSubpath()

    ctx.addPath(arrow)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillPath()

    NSGraphicsContext.restoreGraphicsState()
    if let png = rep.representation(using: .png, properties: [:]) {
        try png.write(to: outDir.appendingPathComponent(name))
    }
}
EOF

if command -v iconutil >/dev/null 2>&1; then
    iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
fi
rm -rf "$ICONSET_DIR"

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>CursorStudio Pro</string>
    <key>CFBundleExecutable</key>
    <string>CursorStudioApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.cursorstudio.pro</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>CursorStudio Pro</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.2</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>CursorStudio Pro 需要录屏权限，用于在您按住修饰键时实时渲染鼠标周围的局部放大镜画面。</string>
</dict>
</plist>
EOF

echo "🔏 Ad-hoc signing $APP_BUNDLE ..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "✅ Packaged native macOS app at: $APP_BUNDLE"
