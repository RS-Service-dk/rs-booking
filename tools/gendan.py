#!/usr/bin/env python3
"""Laver en sikkerhedskopi om til SQL, der kan køres i en tom database (efter alle migrations).
  gpg --import rs-backup-privat-noegle.asc
  gpg -d rs-backup-2027-01-05.asc > kopi.json
  python3 gendan.py kopi.json > gendan.sql
Logins (auth.users og staff) er ikke med og oprettes igen som beskrevet i README."""
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8')); t = d['tabeller']
ORDEN = ['settings', 'services', 'closed_days', 'workers', 'customers', 'vehicles', 'jobs', 'job_parts', 'job_time', 'shifts']
print(f"-- Sikkerhedskopi fra {d['lavet']}\nbegin;")
print('truncate ' + ', '.join('public.' + x for x in ORDEN) + ' restart identity;')
for x in ORDEN:
    r = t[x]
    if not r: continue
    for i in r:
        if x == 'job_parts': i['added_by'] = None
    k = ', '.join('"%s"' % c for c in r[0])
    s = json.dumps(r, ensure_ascii=False)
    q = '$rs$'
    while q in s: q = q[:-1] + 'x$'
    print(f"insert into public.{x} ({k}) overriding system value select {k} from jsonb_populate_recordset(null::public.{x}, {q}{s}{q}::jsonb);")
    if x != 'settings': print(f"select setval(pg_get_serial_sequence('public.{x}', 'id'), (select max(id) from public.{x}));")
print('commit;')
