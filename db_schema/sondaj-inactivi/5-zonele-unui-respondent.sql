-- =====================================================================
-- 5-zonele-unui-respondent.sql — „n-am găsit un grup sau un teren în
-- zona care mă interesează”: ce zone are omul și cine mai caută acolo
--
-- LA CE FOLOSEȘTE
-- Pentru un email personal care îl încurajează să-și facă grupul:
-- „Mai sunt N oameni care caută în aceeași zonă ca tine”. Prima dată
-- pentru Adrian (`costescu.a@`, răspuns la sondaj, 18 dec.). Pentru alt
-- om, schimbi DOAR adresa din blocul `tinta`.
--
-- DOAR SELECT. Nu modifică nimic. Un singur rezultat, coloana `sectiune`
-- (editorul arată doar ultimul rezultat).
--
-- CE ARATĂ
--   · profil        → câte zone a bifat, de când are cont
--   · zona          → pentru fiecare zonă a lui: câți ALȚI oameni reali
--                     o caută, câți dintre ei sunt fără grup, câți o caută
--                     „țintit” (max 5 zone bifate), câte terenuri aprobate
--                     sunt acolo, câte grupuri reale deschise
--   · grup existent → numele grupurilor reale, nearhivate, din zonele lui
--
-- ⚠️ Terenurile și grupurile se leagă de zonă PE TEXT (terenuri.cartier,
--    grupuri.zona). Un nume scris altfel nu apare: 0 nu înseamnă sigur 0.
-- ⚠️ Rezultatul are cifre despre alți oameni, fără nume și fără adrese.
--    Nu se salvează în repo.
-- =====================================================================

with tinta as (
    select p.user_id, p.pseudonym,
           (u.created_at at time zone 'Europe/Bucharest')::date as cont_din
      from public.profiles p
      join auth.users u on u.id = p.user_id
     where lower(p.email) = 'costescu.a@gmail.com'      -- ✏️ adresa omului
),
zonele_lui as (
    select z.id, z.name, c.name as oras
      from public.user_preferred_zones upz
      join tinta t       on t.user_id = upz.user_id
      join public.zones z on z.id = upz.zone_id
      left join public.cities c on c.id = z.city_id
),
-- Aceleași excluderi ca la analiza pe zone (echipa, test, demo,
-- suspendați, `emailuri_stop`).
useri_exclusi as (
    select p.user_id
      from public.profiles p
     where coalesce(p.is_super_admin, false) = true
        or coalesce(p.is_admin, false)       = true
        or coalesce(p.cont_intern, false)    = true
        or lower(p.email) in (
               'liviu.fabian@gmail.com', 'lucianluta@yahoo.com', 'luta.lucian.m@gmail.com',
               'cotofana.carmen@yahoo.com', 'carmen2000ro@yahoo.com', 'raluca.ivanov26@gmail.com',
               'tiberiu.abc.maxim@gmail.com', 'livia.dila@yahoo.com', 'bogdanbatog@gmail.com'
           )
        or lower(p.email) like 'luta.lucian.m+%'
        or lower(p.email) like '%@ltfbstudio.ro'
        or lower(p.email) in (select lower(email) from public.emailuri_stop)
),
useri_reali as (
    select p.user_id
      from public.profiles p
     where p.account_type = 'activ'
       and p.pseudonym is not null
       and coalesce(p.is_demo, false) = false
       and (p.account_status is null or p.account_status = 'active')
       and not exists (select 1 from useri_exclusi e where e.user_id = p.user_id)
       and p.user_id not in (select user_id from tinta)       -- fără el însuși
),
nr_zone as (
    select user_id, count(*) as n from public.user_preferred_zones group by user_id
),
grupuri_reale as (
    select id, nume, zona, admin_id
      from public.grupuri
     where coalesce(is_demo, false) = false
       and status is distinct from 'arhivat'
),
in_grup as (
    select gm.user_id
      from public.grup_membri gm
      join grupuri_reale g on g.id = gm.grup_id
     where gm.status in ('activ', 'pending')
)

select * from (
select 'profil' as sectiune,
       coalesce(t.pseudonym, '?') as zona,
       'zone bifate: ' || (select count(*) from zonele_lui)
       || ', cont din ' || t.cont_din as detaliu
  from tinta t

union all
select 'zona',
       zl.oras || ' / ' || zl.name,
       'alții care o caută: '   || count(distinct upz.user_id)
       || ', fără grup: '        || count(distinct upz.user_id) filter (where ig.user_id is null)
       || ', țintit (≤5 zone): ' || count(distinct upz.user_id) filter (where nz.n <= 5)
       || ', terenuri aprobate: '
       || (select count(*) from public.terenuri te
            where lower(btrim(te.cartier)) = lower(btrim(zl.name))
              and te.status = 'approved'
              and te.deleted_at is null)
       || ', grupuri reale: '
       || (select count(*) from grupuri_reale g
            where lower(coalesce(g.zona, '')) like '%' || lower(zl.name) || '%')
  from zonele_lui zl
  left join public.user_preferred_zones upz
         on upz.zone_id = zl.id
        and upz.user_id in (select user_id from useri_reali)
  left join in_grup ig on ig.user_id = upz.user_id
  left join nr_zone nz on nz.user_id = upz.user_id
 group by zl.id, zl.oras, zl.name

union all
select distinct 'grup existent',
       zl.name,
       g.nume || '  (zona grupului: ' || coalesce(g.zona, '?') || ')'
  from zonele_lui zl
  join grupuri_reale g
    on lower(coalesce(g.zona, '')) like '%' || lower(zl.name) || '%'

) rezultat
order by case sectiune when 'profil' then 1 when 'zona' then 2 else 3 end, zona;
