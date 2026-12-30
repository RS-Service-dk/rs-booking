# rs-booking

Booking-app, kalender, arbejdskort og tidsstempling til Rs-Service.

## Dele

| Del | Hvem bruger den | Mappe |
|---|---|---|
| Booking-app | Kunderne (uden login) | `apps/booking/` |
| Værkstedet: kalender, arbejdskort, tid | Dannie og medarbejdere (med login) | `apps/vaerksted/` (kommer) |
| Database og regler | Supabase (EU) | `supabase/migrations/` |

## Database

Supabase-projektet ligger i Europa. Al adgang styres af regler i databasen (Row Level Security):

- **Kunder uden login** kan kun læse aktive ydelser og lukkedage, hente ledige tider (`booking_slots`) og oprette en booking (`create_booking`). De kan aldrig se kunder, biler eller andres bookinger.
- **Værkstedet (fælles login)** kan se kalender og arbejdskort, skrive noter, stemple tid og sætte status til *Bil modtaget*, *I gang* eller *Klar*.
- **Ejeren** kan alt: bekræfte bookinger, oprette og flytte opgaver, ændre ydelser, åbningstider og lukkedage, og se alles timer.

### Logins og pinkoder

- **Dannie** har sit eget login som ejer.
- **Værkstedet** har ét fælles login, som mekanikerne deler.
- Når man stempler tid på en bil, møder ind eller går hjem, vælger man sit navn og taster sin **personlige 4-cifrede pinkode**. Så er timerne stadig pr. person.
- 5 forkerte pinkoder låser medarbejderen i 15 minutter.
- Medarbejdere, der stopper, sættes til inaktive i stedet for at blive slettet, så deres timer bliver liggende. Skift samtidig værkstedets fælles kode.

### Opsætning af en ny database

1. Supabase → SQL Editor → kør filerne i `supabase/migrations/` i rækkefølge.
2. Opret de to logins: Authentication → Users → *Add user* (Dannie og værkstedet).
3. Kobl dem til rollerne (SQL Editor):

```sql
insert into public.staff (id, name, role)
select id, 'Dannie', 'owner' from auth.users where email = 'DANNIES-MAIL';

insert into public.staff (id, name, role)
select id, 'Værkstedet', 'mechanic' from auth.users where email = 'VÆRKSTEDETS-MAIL';
```

4. Dannie sætter pinkoder på medarbejderne i værkstedsappen.

### Indstillinger

Ligger i tabellen `settings` (én række): åbningstider pr. ugedag, minutter pr. tidspunkt, hvor mange biler der kan være i gang samtidig (`capacity`), hvor mange hverdage frem man tidligst kan booke (`lead_workdays`) og hvor langt frem man kan booke (`horizon_days`).

## Persondata

Kunden bekræfter at have læst `apps/booking/privatliv.html`, og tidspunktet gemmes (`customers.consent_at`). Grundlaget er aftalen og legitim interesse, ikke samtykke. Kunder uden besøg i 5 år slettes automatisk den 1. i måneden (`privat.slet_gamle_kunder`, pg_cron). Rs-Service er dataansvarlig. Supabase er databehandler og har EU-hosting.

## Adresse og åbning for kunder

- Booking: https://booking.rs-service.nu/
- Værksted: https://booking.rs-service.nu/vaerksted/
- Siderne ligger hos one.com i subdomænets egen mappe. `.github/workflows/onecom.yml` lægger `apps/` over ved hver push (hemmeligheden `ONECOM_SFTP`; serverens nøgle er låst i `tools/onecom/known_hosts`). Skiftes SFTP-koden hos one.com, skal hemmeligheden også skiftes.
- Den gamle adresse https://rs-service-dk.github.io/rs-booking/ virker, til alle er flyttet. Logins (mekanikere: brugernavn `værksted`; Dannie: sin mail)
- Indtil åbning viser siden "Online booking åbner mandag den 4. januar", og databasen afviser bookinger.
- Dannie og Michael tester via et testlink med en hemmelig kode (`?test=…`). Koden står ikke i repoet.
  Bookinger lavet med testlinket markeres `is_test`.
- Ny testkode: `update public.settings set test_code_hash = extensions.crypt('NY-KODE', extensions.gen_salt('bf')) where id = 1;`
- Før åbning – slet alle testbookinger og de fiktive kunder/biler:
  ```sql
  delete from public.job_parts where job_id in (select id from public.jobs where is_test);
  delete from public.job_time  where job_id in (select id from public.jobs where is_test);
  delete from public.jobs where is_test;
  delete from public.vehicles  v where not exists (select 1 from public.jobs j where j.vehicle_id = v.id);
  delete from public.customers c where not exists (select 1 from public.jobs j where j.customer_id = c.id);
  ```
- Åbn for kunderne: `update public.settings set booking_open = true where id = 1;`

## Live-overblik (kun Dannie)
Fanen Live viser, hvem der arbejder på hvad, med ure og brugt mod booket tid. `apps/vaerksted/?live=1` er det samme i et vindue for sig. Siden spørger databasen hvert 10. sekund, og henter kun alt igen, når noget er ændret.

## Versionsnummer
Begge apps viser "Version N" nederst og tjekker hvert minut `apps/version.json`. Er der en nyere version, vises en orange stribe "Ny version klar – tryk for at opdatere".
Kør `sh tools/set-version.sh` lige før hver commit, så nummeret følger med.

## Værkstedsskærm (Raspberry Pi 5)
Raspberry Pi OS (64-bit) med skrivebord. Åbn en terminal på Pi'en (ikke som root):
```
curl -fO https://rs-service-dk.github.io/rs-booking/tools/kiosk.sh
bash kiosk.sh && sudo reboot
```
Pi'en starter derefter selv værkstedsappen i fuld skærm. Log ind én gang med værkstedets login. Slå fra igen: `bash kiosk.sh fra`. Kør de to linjer igen for at opdatere kiosk-programmet (kræver ingen adgangskode, når det er sat op).

Skærmtilstand (`?skaerm=1`, huskes i browseren): starter på Mekanikere, går tilbage dertil efter 1 minut uden berøring (3 minutter med åbent arbejdskort), har skærmtastatur, opdaterer sig selv og skjuler Log ud. 5 hurtige tryk på logoet viser Log ud i et minut. Efter 5 minutter uden berøring kommer pauseskærmen (`apps/vaerksted/pause.js`, tekster og tider står øverst i filen). Se den direkte på `apps/vaerksted/pause.html`. Uden for arbejdstid (hverdage 6-18) slukker Pi'en selve skærmen efter 10 minutter uden berøring; tiderne står i `tools/kiosk.sh` (FRA, TIL).

## Sikkerhedskopi
- Hver nat kl. 02:30 henter værkstedsskærmens Pi en krypteret kopi (`backup_export`) og gemmer den i `~/rs-backup` i 90 dage. Er Google Drev sat op (`rclone` med navnet `rsdrev`), lægges den også dér. Dannie ser status under Indstillinger.
- Databasen krypterer selv med en offentlig PGP-nøgle. Den private nøgle ligger hos Dannie og Michael, ikke på Pi'en eller i repoet. Uden den kan kopierne ikke åbnes.
- Opsætning på Pi'en: `curl -fO https://rs-service-dk.github.io/rs-booking/tools/backup.sh && bash backup.sh`. Fingeraftrykket skrives i `privat.backup.token_hash`, og den offentlige nøgle i `privat.backup.public_key`.
- Gendannelse: se toppen af `tools/gendan.py`. Logins er ikke med og oprettes igen.

## Dele på arbejdskortet (slået fra 30. dec. 2026)

Feltet *Dele* er skjult, til AD Danmarks API er klar. Tabellen `job_parts` og al koden er der stadig. Slå til igen med `const DELE = true` i `apps/vaerksted/index.html`.

## Statistik (kun ejer)

Fanen *Statistik* regner på opgaver, stemplet tid og mødetid. Testopgaver er ikke med, pauser er trukket fra, og stempler på over 12 timer tælles ikke med. Tallene pr. medarbejder er en kontrolforanstaltning: medarbejderne skal oplyses om dem.
