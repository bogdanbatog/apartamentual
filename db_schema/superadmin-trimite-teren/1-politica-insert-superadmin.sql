-- =====================================================================
-- 1-politica-insert-superadmin.sql
--
-- LA CE FOLOSEȘTE
-- Superadminul (Lucian, Liviu) vrea să „dea” un teren din lista publică
-- unui grup din care NU face parte. Legătura teren ↔ grup e un rând în
-- `terenuri_likes_grupuri (teren_id, grup_id, added_by)`.
--
-- Azi baza îl refuză: politica de INSERT existentă cere membru activ al
-- grupului. Ștergerea, în schimb, îi e deja permisă de pe 1 august
-- (politica „Super admins can delete group terrain likes”, din
-- `securitate-profiles/7-...sql`), deci aici adăugăm DOAR inserarea.
--
-- CE FACE
-- Adaugă O politică NOUĂ de INSERT. Nu atinge, nu șterge și nu modifică
-- nicio politică existentă. Politicile permisive se combină cu SAU:
-- membrii trec în continuare prin regula lor, superadminul prin asta.
--
-- CE CERE POLITICA NOUĂ
--   · cine scrie e superadmin (`public.is_super_admin()`, aceeași funcție
--     folosită de toate politicile de superadmin din 1 august încoace);
--   · rândul scris poartă numele lui în `added_by` (nu poate scrie în
--     numele altcuiva).
--
-- RISC
-- Mic: deschide scrierea doar pentru cele două conturi de superadmin.
-- Nu atinge `anon`, nu atinge citirea, nu atinge plăți.
-- Plasă de întoarcere (o linie):
--   drop policy "Super admins can link terrain to any group" on public.terenuri_likes_grupuri;
--
-- ⚠️ SE RULEAZĂ ÎNTREG, DINTR-UN SINGUR "Run". Editorul arată doar ultimul
-- rezultat, de aceea la final e o singură interogare de control.
-- =====================================================================


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 1. Politica nouă (rulabilă de mai multe ori fără efect secundar:
-- `drop ... if exists` atinge DOAR politica cu numele ăsta, nou).
-- ─────────────────────────────────────────────────────────────────────
drop policy if exists "Super admins can link terrain to any group"
    on public.terenuri_likes_grupuri;

create policy "Super admins can link terrain to any group"
    on public.terenuri_likes_grupuri
    for insert to authenticated
    with check (
        public.is_super_admin()
        and added_by = auth.uid()
    );


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 2. CONTROL. Toate politicile de pe tabelă, plus dreptul de INSERT
-- al lui `authenticated`.
--
-- CE TREBUIE SĂ VEZI:
--   · rândul nou „Super admins can link terrain to any group”, INSERT;
--   · politica veche de INSERT a membrilor, neschimbată;
--   · „Super admins can delete group terrain likes”, DELETE;
--   · la secțiunea B: `authenticated` are INSERT = da.
-- Dacă lipsește oricare, oprește-te și spune-mi.
-- ─────────────────────────────────────────────────────────────────────
select sectiune, nume, comanda, detaliu
from (
    select 'A. Politici'::text            as sectiune,
           p.policyname::text             as nume,
           p.cmd::text                    as comanda,
           coalesce('USING: ' || p.qual, '') ||
           coalesce('  CHECK: ' || p.with_check, '') as detaliu
      from pg_policies p
     where p.schemaname = 'public'
       and p.tablename  = 'terenuri_likes_grupuri'

    union all

    select 'B. Drept INSERT authenticated',
           'authenticated',
           'INSERT',
           case when has_table_privilege('authenticated',
                     'public.terenuri_likes_grupuri', 'INSERT')
                then 'da' else 'NU — inserarea va pica oricum' end
) x
order by sectiune, comanda, nume;
