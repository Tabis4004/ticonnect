#!/usr/bin/env bash
# Génère les dossiers de plateforme (android/, ios/) que Flutter doit créer
# lui-même, puis ajoute au manifeste Android les permissions nécessaires.
set -e
cd "$(dirname "$0")"

echo "==> Génération du squelette de plateforme"
flutter create . --org com.ticonnect --project-name ticonnect --platforms=android,ios,web

echo "==> Récupération des dépendances"
flutter pub get

MANIFEST=android/app/src/main/AndroidManifest.xml
echo "==> Configuration du manifeste Android"
python3 - "$MANIFEST" <<'PY'
import re, sys
path = sys.argv[1]
xml = open(path, encoding='utf-8').read()

# Permissions : Internet, et localisation (facultative cote utilisateur)
for perm in ('android.permission.ACCESS_COARSE_LOCATION',
             'android.permission.ACCESS_FINE_LOCATION'):
    if perm not in xml:
        xml = re.sub(r'(<manifest[^>]*>)',
                     r'\1\n    <uses-permission android:name="' + perm + '"/>',
                     xml, count=1)

if 'android.permission.INTERNET' not in xml:
    xml = xml.replace('<manifest',
        '<manifest', 1)
    xml = re.sub(r'(<manifest[^>]*>)',
                 r'\1\n    <uses-permission android:name="android.permission.INTERNET"/>',
                 xml, count=1)

open(path, 'w', encoding='utf-8').write(xml)
print("   manifeste mis à jour")
PY

echo
echo "Terminé. Lance l'app avec :"
echo "  flutter run"
