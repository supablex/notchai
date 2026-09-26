#!/bin/bash
set -euo pipefail

notchai_root="$(cd -- "$(dirname -- "$0")" && pwd)"
notchai_build=""
notchai_log="$notchai_root/Derleme.log"

finish_error() {
    local result=$?
    printf '\nKurulum tamamlanamadı. Derleme.log dosyasını kontrol et.\n'
    if [ -s "$notchai_log" ]; then
        printf '\nDerleme günlüğünün son bölümü:\n\n'
        tail -n 80 "$notchai_log" || true
        printf '\n'
    fi
    printf 'Bu pencerenin içeriğini veya Derleme.log dosyasını destek için paylaşabilirsin.\n'
    if [ -n "$notchai_build" ] && [ -d "$notchai_build" ]; then
        printf 'Geçici derleme klasörü: %s\n' "$notchai_build"
    fi
    read -r -p 'Pencereyi kapatmak için Enter: ' _ || true
    exit "$result"
}
trap finish_error ERR

if [ "$(uname -s)" != "Darwin" ]; then
    printf 'NotchAI yalnızca macOS üzerinde kurulabilir. Bu dosyayı Mac üzerinde aç.\n'
    exit 1
fi
notchai_os_major="$(sw_vers -productVersion | cut -d . -f 1)"
if [ "$notchai_os_major" -lt 13 ]; then
    printf 'NotchAI için macOS 13 Ventura veya daha yenisi gerekiyor.\n'
    read -r -p 'Kapatmak için Enter: ' _ || true
    exit 1
fi

printf '\nNotchAI 1.0.6 · Kişisel macOS kurulumu\n\n'
if ! xcrun --find swiftc >/dev/null 2>&1; then
    printf 'Apple Command Line Tools gerekiyor. Apple kurulum penceresi açılacak.\n'
    printf 'Kurulum bitince Kur.command dosyasını yeniden aç. Tam Xcode gerekli değil.\n'
    xcode-select --install || true
    read -r -p 'Bu pencereyi kapatmak için Enter: ' _ || true
    exit 0
fi

notchai_sdk="$(xcrun --sdk macosx --show-sdk-path)"
notchai_arch="$(uname -m)"
notchai_build="$(mktemp -d "${TMPDIR:-/tmp}/notchai-build.XXXXXX")"
notchai_app="$notchai_build/NotchAI.app"
notchai_destination="$HOME/Applications/NotchAI.app"

printf '1/3 · Akış ve sohbet kontrolleri çalıştırılıyor…\n'
xcrun swiftc -swift-version 5 -parse-as-library -sdk "$notchai_sdk" \
    -target "$notchai_arch-apple-macosx13.0" \
    -framework CoreGraphics \
    "$notchai_root/Sources/Core.swift" "$notchai_root/Tests/CoreTests.swift" \
    -o "$notchai_build/CoreTests" >"$notchai_log" 2>&1
"$notchai_build/CoreTests" >>"$notchai_log" 2>&1

printf '2/3 · NotchAI bu Mac için derleniyor; ilk sefer birkaç dakika sürebilir…\n'
mkdir -p "$notchai_app/Contents/MacOS" "$notchai_app/Contents/Resources"
xcrun swiftc -swift-version 5 -O -parse-as-library \
    -sdk "$notchai_sdk" -target "$notchai_arch-apple-macosx13.0" \
    -framework AppKit -framework SwiftUI -framework WebKit -framework CoreGraphics \
    -framework Security -framework ServiceManagement \
    "$notchai_root/Sources/"*.swift \
    -o "$notchai_app/Contents/MacOS/NotchAI" >>"$notchai_log" 2>&1
cp "$notchai_root/Resources/Info.plist" "$notchai_app/Contents/Info.plist"
cp "$notchai_root/Resources/copy-response.js" "$notchai_app/Contents/Resources/copy-response.js"
cp "$notchai_root/Resources/AppIcon.icns" "$notchai_app/Contents/Resources/AppIcon.icns"
/usr/bin/plutil -lint "$notchai_app/Contents/Info.plist" >>"$notchai_log" 2>&1
/usr/bin/codesign --force --sign - "$notchai_app" >>"$notchai_log" 2>&1
/usr/bin/codesign --verify --strict "$notchai_app" >>"$notchai_log" 2>&1

printf '3/3 · Uygulama yerleştiriliyor…\n'
mkdir -p "$HOME/Applications"
if [ -e "$notchai_destination" ]; then
    printf 'Önceki NotchAI kurulumu bulundu. Uygulama açıksa menü simgesinden çık.\n'
    read -r -p 'Önceki kurulum yedeklenip yenisi kurulacak. Devam için Enter: ' _
    notchai_backup="$HOME/Applications/NotchAI-onceki-$(date +%Y%m%d-%H%M%S).app"
    mv "$notchai_destination" "$notchai_backup"
fi
if ! /usr/bin/ditto "$notchai_app" "$notchai_destination"; then
    printf 'Kopyalama başarısız. Derlenmiş uygulama burada korunuyor: %s\n' "$notchai_app"
    exit 1
fi
/usr/bin/open "$notchai_destination"
printf '\nNotchAI açıldı. Fareyi ekranın üst ortasındaki notch bölgesine yaklaştır.\n'
printf 'Menü simgesine sol tık: göster/gizle. Sağ tık: ayarlar ve çıkış.\n'
printf 'Uygulama: %s\n' "$notchai_destination"
printf 'Kurulum bitti; bu Terminal penceresini kapatabilirsin.\n'
trap - ERR
