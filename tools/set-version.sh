#!/bin/sh
# Sætter versionsnummer i begge apps og i apps/version.json.
# Kør lige før hver commit: sh tools/set-version.sh
set -e
cd "$(dirname "$0")/.."
N=$(( $(git rev-list --count HEAD) + 1 ))
D=$(TZ=Europe/Copenhagen date +%Y-%m-%d\ %H:%M)
for f in apps/booking/index.html apps/vaerksted/index.html; do
  sed -i "s/const APP_V = '[^']*', APP_D = '[^']*';/const APP_V = '$N', APP_D = '$D';/" "$f"
done
printf '{"v":"%s","d":"%s"}\n' "$N" "$D" > apps/version.json
echo "Version $N ($D)"
