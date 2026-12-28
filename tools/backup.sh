#!/bin/bash
# Natlig sikkerhedskopi på værkstedsskærmens Raspberry Pi. Kræver ikke sudo.
#   Sæt op:   bash backup.sh       (viser et fingeraftryk, der skal ind i databasen)
#   Kør nu:   ~/.local/bin/rs-backup
# Kopien er krypteret, før den forlader databasen. Den kan kun åbnes med den private nøgle.
set -e
if [ "$(id -u)" = 0 ]; then echo "Kør uden sudo."; exit 1; fi
C="$HOME/.config/rs-backup"; RUN="$HOME/.local/bin/rs-backup"; U="$HOME/.config/systemd/user"
mkdir -p "$C" "$HOME/rs-backup" "$(dirname "$RUN")" "$U"; chmod 700 "$C" "$HOME/rs-backup"
[ -s "$C/token" ] || ( umask 077; head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$C/token" )

cat > "$RUN.ny" <<'RUNFIL'
#!/bin/bash
set -e -o pipefail
API="https://phlggwstoaawvsajtill.supabase.co/rest/v1/rpc"; KEY="sb_publishable_fEzrBxc3UpfEQ-nPyPOh-g_q2bohMLl"
API="${RS_API:-$API}"; D="$HOME/rs-backup"; T="$(cat "$HOME/.config/rs-backup/token")"
F="$D/rs-backup-$(date +%F).asc"
# Nøglen sendes via stdin, så den ikke kan ses i proceslisten
kald(){ curl -sS --fail-with-body --retry 5 --retry-delay 30 --max-time 120 -H "apikey: $KEY" -H "Content-Type: application/json" --data-binary @- "$API/$1"; }
printf '{"p_token":"%s"}' "$T" | kald backup_export | python3 -c 'import json,sys; sys.stdout.write(json.load(sys.stdin))' > "$F.ny"
grep -q "BEGIN PGP MESSAGE" "$F.ny" && grep -q "END PGP MESSAGE" "$F.ny"
mv "$F.ny" "$F"
STED="skærmens Pi (endnu ikke på Google Drev)"
if command -v rclone >/dev/null && rclone listremotes 2>/dev/null | grep -qx 'rsdrev:'; then
  rclone copy "$F" "rsdrev:Rs-Service backup"
  rclone check "$F" "rsdrev:Rs-Service backup" --one-way >/dev/null 2>&1
  STED="Google Drev og skærmens Pi"
fi
find "$D" -name 'rs-backup-*.asc' -mtime +90 -delete
printf '{"p_token":"%s","p_note":"%s"}' "$T" "$STED" | kald backup_saved
echo "Sikkerhedskopi gemt: $F ($STED)"
RUNFIL
chmod +x "$RUN.ny"; mv "$RUN.ny" "$RUN"

printf '[Unit]\nDescription=Rs-Service sikkerhedskopi\n[Service]\nType=oneshot\nExecStart=%%h/.local/bin/rs-backup\n' > "$U/rs-backup.service"
printf '[Unit]\nDescription=Rs-Service sikkerhedskopi hver nat\n[Timer]\nOnCalendar=*-*-* 02:30\nPersistent=true\n[Install]\nWantedBy=timers.target\n' > "$U/rs-backup.timer"
systemctl --user daemon-reload && systemctl --user enable --now rs-backup.timer
echo; echo "Sat op. Fingeraftryk til databasen (ikke hemmeligt):"; sha256sum "$C/token" | cut -c1-64
