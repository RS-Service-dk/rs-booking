-- 0016: Mekanikerne ser kun oplysninger om bilen. Navn, telefon og firma på kunden kan kun ejeren læse
-- (politikken "ejer styrer kunder" gælder stadig). Kundens e-mail var i forvejen kun for ejeren.
drop policy if exists "personale læser kunder" on public.customers;
