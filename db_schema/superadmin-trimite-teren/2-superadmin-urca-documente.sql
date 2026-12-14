-- =====================================================================
-- 2-superadmin-urca-documente.sql
--
-- LA CE FOLOSEȘTE
-- Lucian vrea să vadă și să folosească, pe pagina grupului, formularul
-- „Pune un teren găsit de voi”, la fel ca membrii. Formularul face patru
-- scrieri; pentru superadmin stau așa:
--   1. `terenuri` (pending)        → merge deja: oricine logat își pune
--                                    propriul teren („Users can create
--                                    their own terenuri”, 000_init.sql).
--   2. `terenuri_likes_grupuri`    → merge din fișierul 1 al acestui folder.
--   3. `grup_teren_voturi` (👍)    → NU îl cerem: superadminul nu votează,
--                                    pagina sare peste pasul ăsta.
--   4. documentele terenului       → AICI. Două reguli lipsesc:
--        a) rândul din `teren_atasamente` (azi: doar membri / fondator);
--        b) fișierul din bucketul privat `teren-documente` (la fel).
--
-- CE FACE
-- Adaugă DOUĂ politici NOI de INSERT, doar pentru superadmin. Nu atinge,
-- nu șterge și nu modifică nicio politică existentă (permisivele se
-- combină cu SAU). Citirea îi era deja dată superadminului
-- (`ta_select_superadmin`, în `superadmin-vede-impartirea/2-politici.sql`;
-- citirea din bucket e în `3-atasamente-teren.sql`).
--
-- Ștergerea NU se lărgește: superadminul își poate șterge doar ce a urcat
-- el (regulile existente „cine a adăugat șterge”).
--
-- RISC
-- Mic: deschide scrierea în dosarul privat al oricărui grup, dar doar celor
-- două conturi de superadmin. `anon` neatins, plăți neatinse.
-- Plasă de întoarcere (două linii):
--   drop policy ta_insert_superadmin on public.teren_atasamente;
--   drop policy "Superadmin urca documente de teren" on storage.objects;
--
-- ⚠️ SE RULEAZĂ ÎNTREG, DINTR-UN SINGUR "Run". La final, un singur control.
-- =====================================================================


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 1. Rândul din dosarul terenului (`teren_atasamente`).
-- Doar superadmin, și doar sub numele lui (`adaugat_de`).
-- ─────────────────────────────────────────────────────────────────────
drop policy if exists ta_insert_superadmin on public.teren_atasamente;
create policy ta_insert_superadmin on public.teren_atasamente
    for insert to authenticated
    with check (
        (select public.is_super_admin())
        and adaugat_de = auth.uid()
    );


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 2. Fișierul în bucketul privat `teren-documente`.
-- Doar în bucketul ăsta, doar superadmin.
-- ─────────────────────────────────────────────────────────────────────
drop policy if exists "Superadmin urca documente de teren" on storage.objects;
create policy "Superadmin urca documente de teren"
    on storage.objects for insert to authenticated
    with check (
        bucket_id = 'teren-documente'
        and (select public.is_super_admin())
    );


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 3. CONTROL. Politicile de superadmin pe cele trei locuri atinse
-- de formular, plus politicile de ștergere din dosar (ca reper).
--
-- CE TREBUIE SĂ VEZI (minim):
--   · teren_atasamente / ta_insert_superadmin / INSERT      ← nou
--   · teren_atasamente / ta_select_superadmin / SELECT      ← deja existent
--   · storage.objects  / Superadmin urca documente de teren / INSERT ← nou
--   · terenuri_likes_grupuri / Super admins can link terrain to any group
-- Dacă `ta_select_superadmin` LIPSEȘTE, spune-mi: înseamnă că fișierul
-- din 2 decembrie n-a fost rulat și nu vei vedea documentele urcate.
-- ─────────────────────────────────────────────────────────────────────
select p.schemaname::text || '.' || p.tablename::text as tabela,
       p.policyname::text                             as politica,
       p.cmd::text                                    as comanda
  from pg_policies p
 where (p.schemaname = 'public'
        and p.tablename in ('teren_atasamente', 'terenuri_likes_grupuri')
        and (p.policyname ilike '%superadmin%'
             or p.policyname ilike '%super admin%'
             or p.cmd = 'DELETE'))
    or (p.schemaname = 'storage'
        and p.tablename = 'objects'
        and (p.policyname ilike '%teren%'))
 order by tabela, comanda, politica;
