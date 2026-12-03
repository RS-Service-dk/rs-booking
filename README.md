# rs-booking

Booking-app, kalender, arbejdskort og tidsstempling til Rs-Service.

## Dele

| Del | Hvem bruger den | Mappe |
|---|---|---|
| Booking-app | Kunderne (uden login) | `apps/booking/` (kommer) |
| Værkstedet: kalender, arbejdskort, tid | Dannie og medarbejdere (med login) | `apps/vaerksted/` (kommer) |
| Database og regler | Supabase (EU) | `supabase/migrations/` |

## Database

Supabase-projektet ligger i Europa. Al adgang styres af regler i databasen (Row Level Security):

- **Kunder uden login** kan kun læse aktive ydelser og lukkedage, hente ledige tider (`booking_slots`) og oprette en booking (`create_booking`). De kan aldrig se kunder, biler eller andres bookinger.
- **Mekanikere** kan se kalender og arbejdskort, skrive noter, tilføje dele, stemple tid og sætte status til *Bil modtaget*, *I gang* eller *Klar*.
- **Ejeren** kan alt: bekræfte bookinger, oprette og flytte opgaver, ændre ydelser, åbningstider og lukkedage, og se alles timer.

### Opsætning af en ny database

1. Supabase → SQL Editor → indsæt `supabase/migrations/0001_init.sql` → Run.
2. Opret logins: Authentication → Users → *Invite user* for hver medarbejder.
3. Gør dem til medarbejdere (SQL Editor):

```sql
insert into public.staff (id, name, role)
select id, 'Dannie', 'owner' from auth.users where email = 'DANNIES-MAIL';

insert into public.staff (id, name, role)
select id, 'Navn', 'mechanic' from auth.users where email = 'MEKANIKERENS-MAIL';
```

### Indstillinger

Ligger i tabellen `settings` (én række): åbningstider pr. ugedag, minutter pr. tidspunkt, hvor mange biler der kan være i gang samtidig (`capacity`), hvor mange hverdage frem man tidligst kan booke (`lead_workdays`) og hvor langt frem man kan booke (`horizon_days`).

## Persondata

Kunden giver samtykke i appen, og tidspunktet gemmes (`customers.consent_at`). Rs-Service er dataansvarlig. Supabase er databehandler og har EU-hosting.
