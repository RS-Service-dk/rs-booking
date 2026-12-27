#!/bin/bash
# Gør en Raspberry Pi (Raspberry Pi OS med skrivebord) til værkstedsskærm for Rs-Service.
#   Slå til:  bash kiosk.sh
#   Slå fra:  bash kiosk.sh fra
# Kan køres igen uden problemer. Gemmer ingen kodeord.
set -e
URL="https://rs-service-dk.github.io/rs-booking/apps/vaerksted/"
AUTO="$HOME/.config/labwc/autostart"
RUN="$HOME/.local/bin/rs-kiosk"

if [ "$(id -u)" = 0 ]; then echo "Kør uden sudo – scriptet spørger selv, når det skal bruges."; exit 1; fi

fjern(){ if [ -f "$AUTO" ]; then sed -i '/rs-kiosk/d' "$AUTO"; fi; }

if [ "$1" = "fra" ]; then
  fjern; pkill -f "$RUN" || true; pkill -f chromium || true
  echo "Kiosk er slået fra. Pi'en starter nu på det almindelige skrivebord."; exit 0
fi

if ! command -v chromium >/dev/null && ! command -v chromium-browser >/dev/null; then
  echo "Installerer Chromium…"; sudo apt-get update && sudo apt-get install -y chromium
fi

mkdir -p "$(dirname "$AUTO")" "$(dirname "$RUN")"
cat > "$RUN" <<KIOSK
#!/bin/bash
# Startes af labwc. Venter på nettet, og starter browseren igen, hvis den lukker.
CH=\$(command -v chromium || command -v chromium-browser)
until curl -sfo /dev/null --max-time 10 "$URL"; do sleep 3; done
while true; do
  # Ingen "gendan sider"-boble efter strømsvigt
  P="\$HOME/.config/chromium/Default/Preferences"
  [ -f "\$P" ] && sed -i 's/"exit_type":"[^"]*"/"exit_type":"Normal"/; s/"exited_cleanly":false/"exited_cleanly":true/' "\$P"
  "\$CH" --kiosk --ozone-platform=wayland --password-store=basic --no-first-run --noerrdialogs \\
    --disable-infobars --disable-session-crashed-bubble --disable-features=Translate \\
    --overscroll-history-navigation=0 --disable-pinch "$URL"
  sleep 3
done
KIOSK
chmod +x "$RUN"
fjern; echo "$RUN &" >> "$AUTO"

echo "Slår pauseskærm fra og automatisk login til…"
sudo raspi-config nonint do_blanking 1
sudo raspi-config nonint do_boot_behaviour B4

echo; echo "Færdig. Genstart med:  sudo reboot"
