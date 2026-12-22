#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE_DIR="$ROOT_DIR/.theme_cache"
EXTRACT_DIR="$CACHE_DIR/extracted"
OUT_DIR="$ROOT_DIR/Resources/Themes"
USER_APP_SUPPORT="$HOME/Library/Application Support/CursorStudioPro/Themes"

mkdir -p "$CACHE_DIR" "$EXTRACT_DIR" "$OUT_DIR" "$USER_APP_SUPPORT"

download_if_missing() {
    local file="$1"
    local url="$2"
    if [[ ! -s "$CACHE_DIR/$file" ]]; then
        echo "⬇ Downloading $file ..."
        curl -fL -o "$CACHE_DIR/$file" "$url"
    fi
}

download_if_missing "Bibata-Modern-Ice.tar.xz" \
    "https://github.com/ful1e5/Bibata_Cursor/releases/download/v2.0.7/Bibata-Modern-Ice.tar.xz"
download_if_missing "Bibata-Modern-Classic.tar.xz" \
    "https://github.com/ful1e5/Bibata_Cursor/releases/download/v2.0.7/Bibata-Modern-Classic.tar.xz"
download_if_missing "catppuccin-mocha-dark-cursors.zip" \
    "https://github.com/catppuccin/cursors/releases/download/v2.0.0/catppuccin-mocha-dark-cursors.zip"
download_if_missing "phinger-cursors-variants.tar.bz2" \
    "https://github.com/phisch/phinger-cursors/releases/download/v2.2/phinger-cursors-variants.tar.bz2"
download_if_missing "capitaine-linux.zip" \
    "https://github.com/sainnhe/capitaine-cursors/releases/download/r5/Linux.zip"

rm -rf "$EXTRACT_DIR"
mkdir -p "$EXTRACT_DIR/bibata-ice" "$EXTRACT_DIR/bibata-classic" "$EXTRACT_DIR/catppuccin" "$EXTRACT_DIR/phinger" "$EXTRACT_DIR/capitaine"

echo "📦 Extracting theme archives..."
tar -xf "$CACHE_DIR/Bibata-Modern-Ice.tar.xz" -C "$EXTRACT_DIR/bibata-ice"
tar -xf "$CACHE_DIR/Bibata-Modern-Classic.tar.xz" -C "$EXTRACT_DIR/bibata-classic"
ditto -x -k "$CACHE_DIR/catppuccin-mocha-dark-cursors.zip" "$EXTRACT_DIR/catppuccin"
tar -xf "$CACHE_DIR/phinger-cursors-variants.tar.bz2" -C "$EXTRACT_DIR/phinger"
ditto -x -k "$CACHE_DIR/capitaine-linux.zip" "$EXTRACT_DIR/capitaine"

echo "🔨 Building ThemePackagerCLI..."
cd "$ROOT_DIR"
swift build --product ThemePackagerCLI
CLI_BIN="$(swift build --show-bin-path)/ThemePackagerCLI"

"$CLI_BIN" \
    "$EXTRACT_DIR/bibata-ice/Bibata-Modern-Ice" \
    "com.cursorstudio.bundled.bibata-modern-ice" \
    "Bibata Modern Ice (冰白圆润)" \
    "Abdulkaiz Khatri (Bibata)" \
    "$OUT_DIR/01-bibata-modern-ice.cape" \
    28.0

"$CLI_BIN" \
    "$EXTRACT_DIR/bibata-classic/Bibata-Modern-Classic" \
    "com.cursorstudio.bundled.bibata-modern-classic" \
    "Bibata Modern Classic (曜石黑)" \
    "Abdulkaiz Khatri (Bibata)" \
    "$OUT_DIR/02-bibata-modern-classic.cape" \
    28.0

"$CLI_BIN" \
    "$EXTRACT_DIR/catppuccin/catppuccin-mocha-dark-cursors" \
    "com.cursorstudio.bundled.catppuccin-mocha-dark" \
    "Catppuccin Mocha (莫兰迪暗夜)" \
    "Catppuccin Org" \
    "$OUT_DIR/03-catppuccin-mocha-dark.cape" \
    28.0

"$CLI_BIN" \
    "$EXTRACT_DIR/phinger/phinger-cursors-dark" \
    "com.cursorstudio.bundled.phinger-cursors-dark" \
    "Phinger Cursors Dark (极客精绘)" \
    "Philipp Schaffrath" \
    "$OUT_DIR/04-phinger-cursors-dark.cape" \
    28.0

"$CLI_BIN" \
    "$EXTRACT_DIR/capitaine/Capitaine Cursors" \
    "com.cursorstudio.bundled.capitaine-cursors" \
    "Capitaine Cursors (现代扁平)" \
    "Keefer Rourke" \
    "$OUT_DIR/05-capitaine-cursors.cape" \
    28.0

cp -f "$OUT_DIR"/*.cape "$USER_APP_SUPPORT/"
echo "✨ Installed all 5 themes to $OUT_DIR and $USER_APP_SUPPORT"
