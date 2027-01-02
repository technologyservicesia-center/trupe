#!/bin/bash
# Monta o app. Uso: scripts/montar-app.sh [demo]
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=release; NOME="Trupe"; ID="local.painel-claude"
if [ "${1:-}" = demo ]; then CONFIG=debug; NOME="Trupe Demo"; ID="local.painel-claude.demo"; fi
# Só as versões travadas no Package.resolved: nenhuma dependência muda sozinha.
montar() { swift build -c "$CONFIG" --only-use-versions-from-resolved-file "$@"; }
montar --product PainelApp
APP="dist/$NOME.app"; C="$APP/Contents"
rm -rf "$APP"; mkdir -p "$C/MacOS" "$C/Resources" .build/AppIcon.iconset
cp "$(montar --show-bin-path)/PainelApp" "$C/MacOS/PainelApp"
# O compilador grava no programa o caminho desta pasta, com o nome do usuário do Mac: sai antes de assinar, porque o app vai para outras pessoas.
strip -S "$C/MacOS/PainelApp"
if grep -qaF "$HOME" "$C/MacOS/PainelApp"; then echo "O programa ainda leva o caminho $HOME. Não publique." >&2; exit 1; fi
# A licença do terminal pede que o texto dela acompanhe o app.
install -m 644 .build/checkouts/SwiftTerm/LICENSE "$C/Resources/Licenca-SwiftTerm.txt"
swiftc -swift-version 6 -parse-as-library -o .build/icone scripts/icone.swift Sources/PainelApp/{Tema,FontePixel,Bichinho,Fantasia}.swift
.build/icone .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$C/Resources/AppIcon.icns"
cat > "$C/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NOME</string>
<key>CFBundleDisplayName</key><string>$NOME</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleExecutable</key><string>PainelApp</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.2</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSDownloadsFolderUsageDescription</key><string>A faxina procura instaladores antigos e downloads pela metade, e nada sai daqui sem o seu ok. A sala Código e o terminal usam os projetos que você guarda aqui. O sim vale para a Trupe inteira.</string>
<key>NSDesktopFolderUsageDescription</key><string>A sala Código e o terminal usam os projetos que você guarda na Mesa. O sim vale para a Trupe inteira.</string>
<key>NSDocumentsFolderUsageDescription</key><string>A sala Código e o terminal usam os projetos que você guarda em Documentos. O sim vale para a Trupe inteira.</string>
<key>NSRemovableVolumesUsageDescription</key><string>A sala Código e o terminal usam os projetos que você guarda num disco externo. O sim vale para a Trupe inteira.</string>
<key>NSLocalNetworkUsageDescription</key><string>Um programa que você abriu no terminal quer falar com outro aparelho da sua rede. O sim vale para a Trupe inteira.</string>
<key>NSAppleEventsUsageDescription</key><string>Um programa que você abriu no terminal quer controlar outro app deste Mac. O sim vale para a Trupe inteira.</string>
</dict></plist>
P
# Com a execução protegida, outro programa não consegue se enfiar na Trupe para usar as permissões e as senhas liberadas a ela.
# O terminal roda programas que pedem para controlar outros apps: sem esta licença, o macOS negaria sem perguntar.
cat > .build/licencas.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.automation.apple-events</key><true/></dict></plist>
P
codesign --force --options runtime --entitlements .build/licencas.plist --sign - "$APP"
echo "Pronto: $APP"
