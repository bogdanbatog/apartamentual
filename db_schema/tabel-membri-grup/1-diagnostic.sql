-- ═══════════════════════════════════════════════════════════════════════════
-- CINE POATE CITI ȘI SCRIE PREFERINȚELE MEMBRILOR (`grup_membru_preferinte`)
-- STRICT SELECT pe catalog. Nu schimbă nimic. Rulabil oricând.
-- 13 decembrie 2026
--
-- DE CE. Pasul 2 din planul paginii de grup: preferințele membrilor (camere,
-- suprafață, cash pentru teren, credit sau tranșe) ies din pagina de
-- împărțire și apar ca tabel în pagina grupului. Tabela conține SUME DE BANI.
-- În repo, politicile spun: citesc doar membrii activi, fondatorul și
-- superadminii; fiecare scrie doar rândul lui; `anon` nu are niciun drept.
-- Interogarea asta verifică dacă baza LIVE arată la fel, înainte să punem
-- tabelul în fața tuturor membrilor.
--
-- CE TREBUIE SĂ VEZI (rezultat bun):
--   · rls = 'RLS pornit'
--   · politici: gmp_select_membri, gmp_select_superadmin (SELECT),
--     gmp_insert_propriu (INSERT), gmp_update_propriu (UPDATE),
--     gmp_delete_propriu (DELETE). NICIO politică cu `true` la citire.
--   · drepturi: `authenticated` are SELECT/INSERT/UPDATE/DELETE;
--     `anon` NU apare deloc.
--   · coloana `mod_plata`: 'încă nu există' (o adaugă scriptul 2).
--
-- ⚠️ Un singur rezultat: editorul SQL din Supabase arată doar ultima
--    interogare dintr-un tab, de aceea totul e un UNION ALL cu `sectiune`.
-- ═══════════════════════════════════════════════════════════════════════════

-- 1. RLS pornit pe tabelă?
select '1-rls' as sectiune,
       case when c.relrowsecurity then 'RLS pornit' else '⚠️ RLS OPRIT' end as ce,
       '' as detalii
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relname = 'grup_membru_preferinte'

union all

-- 2. Politicile, cu condiția întreagă (ca să se vadă dacă vreuna e `true`)
select '2-politica',
       p.policyname || ' (' || p.cmd || ', ' || array_to_string(p.roles, ',') || ')',
       'using: ' || coalesce(p.qual, '-') || ' | check: ' || coalesce(p.with_check, '-')
  from pg_policies p
 where p.schemaname = 'public' and p.tablename = 'grup_membru_preferinte'

union all

-- 3. Drepturile pe tabelă, pe roluri
select '3-drepturi',
       g.grantee,
       string_agg(g.privilege_type, ', ' order by g.privilege_type)
  from information_schema.role_table_grants g
 where g.table_schema = 'public' and g.table_name = 'grup_membru_preferinte'
   and g.grantee in ('anon', 'authenticated', 'public', 'PUBLIC')
 group by g.grantee

union all

-- 4. Coloana nouă există deja?
select '4-coloana-mod_plata',
       case when exists (select 1 from information_schema.columns
                          where table_schema = 'public'
                            and table_name = 'grup_membru_preferinte'
                            and column_name = 'mod_plata')
            then 'există deja' else 'încă nu există' end,
       ''

union all

-- 5. Câte rânduri sunt azi (doar numărul, fără conținut)
select '5-randuri',
       count(*)::text || ' rânduri, în ' || count(distinct grup_id)::text || ' grupuri',
       ''
  from public.grup_membru_preferinte

order by 1, 2;
