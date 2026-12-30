-- 0017: Biler uden nummerplade. Feltet vehicles.plate må også være et stelnummer eller en fri tekst (fx et navn).
-- Nummerplader og stelnumre er stadig unikke. Fri tekst er ikke, for to kunder kan godt have hver sin "Trailer".
alter table public.vehicles drop constraint if exists vehicles_plate_key;
create unique index if not exists vehicles_reg_unik on public.vehicles (plate)
  where plate ~ '^[A-ZÆØÅ0-9]+$' and plate ~ '[0-9]';
create index if not exists vehicles_plate_idx on public.vehicles (plate);
