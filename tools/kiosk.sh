#!/bin/bash
# Gør en Raspberry Pi (Raspberry Pi OS med skrivebord) til værkstedsskærm for Rs-Service.
#   Slå til:  bash kiosk.sh
#   Slå fra:  bash kiosk.sh fra
# Kan køres igen uden problemer. Gemmer ingen kodeord.
set -e
URL="https://rs-service-dk.github.io/rs-booking/apps/vaerksted/?skaerm=1"
AUTO="$HOME/.config/labwc/autostart"
RUN="$HOME/.local/bin/rs-kiosk"

if [ "$(id -u)" = 0 ]; then echo "Kør uden sudo – scriptet spørger selv, når det skal bruges."; exit 1; fi

fjern(){ if [ -f "$AUTO" ]; then sed -i '/rs-kiosk/d' "$AUTO"; fi; }

if [ "$1" = "fra" ]; then
  fjern; pkill -f "$RUN" || true; pkill -x swayidle || true; pkill -f chromium || true
  echo "Kiosk er slået fra. Pi'en starter nu på det almindelige skrivebord."; exit 0
fi

if ! command -v chromium >/dev/null && ! command -v chromium-browser >/dev/null; then
  echo "Installerer Chromium…"; sudo apt-get update && sudo apt-get install -y chromium
fi

NY=1; if grep -qs rs-kiosk "$AUTO"; then NY=0; fi
mkdir -p "$(dirname "$AUTO")" "$(dirname "$RUN")"
cat > "$RUN.ny" <<'KIOSK'
#!/bin/bash
# Startes af labwc. Åbner værkstedsappen i fuld skærm, når der er net.
# Er nettet væk i 5 minutter, lukkes appen, så skrivebordet kan bruges til at vælge wifi.
# Appen åbner selv igen, når nettet er tilbage.
URL="__URL__"
PAUSE="${RS_PAUSE:-20}"; MAKS="${RS_MAKS:-15}"      # 15 x 20 sek. = 5 minutter
CH=$(command -v chromium || command -v chromium-browser)
P="$HOME/.config/chromium/Default/Preferences"
svarer(){ curl -so /dev/null --connect-timeout 5 --max-time 10 "$1"; }
# Nettet regnes kun for væk, hvis ingen af tre uafhængige steder svarer
net(){ svarer "$URL" || svarer https://phlggwstoaawvsajtill.supabase.co/ || svarer https://www.raspberrypi.com/; }
trap 'kill "$B" "$NAT" 2>/dev/null; exit 0' TERM INT

# Uden for arbejdstid (hverdage 6-18) slukker skærmen efter 10 minutter uden berøring. Et tryk tænder den igen.
FRA=6; TIL=18; SLUK="${RS_SLUK:-600}"
nat(){
  local I="" D H
  trap '[ -n "$I" ] && kill "$I" 2>/dev/null; wlopm --on "*" 2>/dev/null; exit 0' TERM INT
  wlopm --on '*' 2>/dev/null
  while true; do
    D=$(date +%u); H=$(date +%-H)
    if [ "$D" -ge 6 ] || [ "$H" -lt "$FRA" ] || [ "$H" -ge "$TIL" ]; then
      if [ -z "$I" ] || ! kill -0 "$I" 2>/dev/null; then
        swayidle -w timeout "$SLUK" "wlopm --off '*'" resume "wlopm --on '*'" >/dev/null 2>&1 & I=$!
      fi
    elif [ -n "$I" ]; then
      kill "$I" 2>/dev/null; wait "$I" 2>/dev/null; I=""; wlopm --on '*' 2>/dev/null
    fi
    sleep "${RS_TJEK:-30}" & wait $!
  done
}
if command -v swayidle >/dev/null && command -v wlopm >/dev/null; then nat & NAT=$!; fi

while true; do
  until curl -sfo /dev/null --connect-timeout 5 --max-time 10 "$URL"; do sleep 3; done
  # Ingen "gendan sider"-boble efter strømsvigt, og spørg aldrig om at gemme kodeord
  python3 - "$P" <<'PY'
import json, os, sys
p = sys.argv[1]; d = {}
try: d = json.load(open(p))
except Exception: pass
d.setdefault('profile', {}).update(exit_type='Normal', exited_cleanly=True, password_manager_enabled=False)
d['credentials_enable_service'] = False
os.makedirs(os.path.dirname(p), exist_ok=True)
json.dump(d, open(p + '.ny', 'w')); os.replace(p + '.ny', p)
PY
  "$CH" --kiosk --ozone-platform=wayland --password-store=basic --no-first-run --noerrdialogs \
    --disable-infobars --disable-session-crashed-bubble --disable-features=Translate \
    --overscroll-history-navigation=0 --disable-pinch "$URL" &
  B=$!; N=0
  while kill -0 "$B" 2>/dev/null; do
    sleep "$PAUSE"
    if net; then N=0; else N=$((N + 1)); fi
    if [ "$N" -ge "$MAKS" ]; then kill "$B" 2>/dev/null; wait "$B" 2>/dev/null; break; fi
  done
  sleep 3
done
KIOSK
sed -i "s|__URL__|$URL|" "$RUN.ny"
chmod +x "$RUN.ny"; mv "$RUN.ny" "$RUN"

if [ "$NY" = 1 ]; then
  echo "Slår pauseskærm fra og automatisk login til…"
  sudo raspi-config nonint do_blanking 1
  sudo raspi-config nonint do_boot_behaviour B4
  echo "$RUN &" >> "$AUTO"
  echo; echo "Færdig. Genstart med:  sudo reboot"
else
  # Allerede sat op: genstart kun browseren med det nye program (kræver ingen adgangskode)
  pkill -f "$RUN" || true; pkill -x swayidle || true; pkill -f chromium || true; sleep 2
  export XDG_RUNTIME_DIR="/run/user/$(id -u)"; export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
  setsid nohup "$RUN" >/dev/null 2>&1 < /dev/null &
  echo "Færdig. Skærmen er opdateret og starter igen om et øjeblik."
fi
