-- =====================================================================
-- 4-lot-pentru-email.sql — sondajul „de ce sunt inactivi”, pasul (d)
--
-- LA CE FOLOSEȘTE
-- Lista celor care primesc emailul cu linkul spre sondaj
-- (`apartamentual.ro/sondaj.html?j=<jeton>`). Rezultatul → Download CSV
-- → îl dai scriptului `scripts/emailuri-sondaj/trimite-emailuri-sondaj.js`
-- cu `--csv=`.
--
-- SE RULEAZĂ ÎN ZIUA TRIMITERII, întreg, dintr-un singur "Run".
--
-- CE FACE
--   Bloc 1. Creează câte un jeton pentru fiecare om din listă care nu are
--           încă unul (`on conflict do nothing`: cine are, îl păstrează;
--           a doua rulare nu schimbă jetoanele deja trimise).
--   Bloc 2. Scoate lista: email, nume, jeton + coloane de citit cu ochiul.
--
-- CINE INTRĂ (regula din `js/sondaj.js`, plus filtrele de la campanii)
--   · cont viu: `account_type = 'activ'`, nesuspendat, email confirmat
--   · NU e al casei (admin, superadmin, demo, `cont_intern`, adresele noastre)
--   · NU e dezabonat de la newsletter și NU e în `emailuri_stop`
--   · NU e într-un grup REAL: nici `activ`/`pending` într-un grup care nu e
--     exemplu (`is_demo`) și nu e `arhivat`, nici fondatorul unui astfel
--     de grup. (Cine e doar într-un exemplu sau într-un grup arhivat intră.)
--   · NU a terminat deja sondajul (pe site sau din email)
--   · cont mai vechi de 30 de zile (ca la „trezire”: celor proaspeți
--     „ce ți-a lipsit” le-ar suna prematur). Scriptul verifică a doua oară.
--   · profilul complet NU e cerut: și cei care s-au oprit la profil sunt
--     exact oamenii pe care vrem să-i înțelegem. Coloana `profil_complet`
--     e doar de citit.
--
-- COLOANE
--   email, nume, jeton, cont_din → le cere scriptul
--   profil_complet, pe_site, zile_de_la_logare → doar de citit cu ochiul.
--   `pe_site` = 'inchis' înseamnă că a închis caseta de pe site de două
--   ori; primește totuși emailul (răspunsul din email îi înlocuiește
--   rândul, vezi 3-pagina-din-email.sql). Dacă nu vrei, scoate-l cu --fara.
--
-- RISC
-- Mic. Singura scriere: rânduri noi în `sondaj_jetoane` (tabelă închisă,
-- nu o vede nimeni din site). Nu atinge `profiles`, grupuri sau plăți.
-- Un jeton creat pentru cineva pe care îl scoți apoi din listă nu strică
-- nimic: nu-l primește nimeni.
--
-- Plasă de întoarcere (doar dacă vrei să anulezi lotul ÎNAINTE de
-- trimitere; după trimitere linkurile ar înceta să meargă):
--   delete from public.sondaj_jetoane
--    where created_at::date = current_date
--      and user_id <> '2eeda07d-6255-4f6b-a294-0369bcf24bde';
-- =====================================================================


-- ─────────────────────────────────────────────────────────────────────
-- Lista, ca vedere temporară, ca s-o folosim și la inserare, și la
-- citire, fără s-o scriem de două ori. `temporary` = dispare singură la
-- finalul rulării, nu rămâne nimic în bază.
-- ─────────────────────────────────────────────────────────────────────
create or replace temporary view lot_sondaj as
with exclusi as (
    -- Identic cu blocul din campaniile anterioare (newsletter 7 nov.).
    -- ⚠️ Nu prinde oamenii casei cu Gmail personal; lista se citește cu ochiul.
    select p.user_id
      from public.profiles p
     where coalesce(p.is_super_admin, false) = true
        or coalesce(p.is_admin, false)       = true
        or coalesce(p.is_demo, false)        = true
        or coalesce(p.cont_intern, false)    = true
        or lower(p.email) in (
               'liviu.fabian@gmail.com',
               'lucianluta@yahoo.com',
               'luta.lucian.m@gmail.com',
               'cotofana.carmen@yahoo.com',
               'carmen2000ro@yahoo.com',
               'raluca.ivanov26@gmail.com',
               'tiberiu.abc.maxim@gmail.com',
               'livia.dila@yahoo.com'
           )
        or lower(p.email) like 'luta.lucian.m+%'
        or lower(p.email) like '%@ltfbstudio.ro'
),
nu_vor as (
    select lower(email) as email from public.newsletter_subscribers where status = 'unsubscribed'
    union
    select email from public.emailuri_stop
),
grupuri_reale as (
    select id, admin_id
      from public.grupuri
     where coalesce(is_demo, false) = false
       and status is distinct from 'arhivat'
),
in_grup as (
    select gm.user_id
      from public.grup_membri gm
      join grupuri_reale g on g.id = gm.grup_id
     where gm.status in ('activ', 'pending')
    union
    select admin_id from grupuri_reale where admin_id is not null
)
select
    p.user_id,
    lower(p.email)                                            as email,
    nullif(trim(coalesce(p.pseudonym, '')), '')               as nume,
    -- Ziua la ora României, nu UTC.
    (u.created_at at time zone 'Europe/Bucharest')::date      as cont_din,
    public.profil_complet(p.user_id)                          as profil_complet,
    (select r.stare from public.sondaj_raspunsuri r
      where r.user_id = p.user_id limit 1)                    as pe_site,
    extract(day from now() - u.last_sign_in_at)::int          as zile_de_la_logare
  from public.profiles p
  join auth.users u on u.id = p.user_id
 where p.account_type = 'activ'
   -- ⚠️ `account_status` e NULL la conturile vechi; NULL înseamnă activ.
   and (p.account_status is null or p.account_status = 'active')
   and u.email_confirmed_at is not null
   and p.email is not null
   and p.user_id not in (select user_id from exclusi)
   and lower(p.email) not in (select email from nu_vor)
   and p.user_id not in (select user_id from in_grup)
   and not exists (select 1 from public.sondaj_raspunsuri r
                    where r.user_id = p.user_id and r.stare = 'terminat')
   and u.created_at < now() - interval '30 days';


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 1. Jetoanele. Cine are deja unul (de exemplu jetonul tău de
-- probă) îl păstrează.
-- ─────────────────────────────────────────────────────────────────────
insert into public.sondaj_jetoane (user_id)
select user_id from lot_sondaj
on conflict (user_id) do nothing;


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 2. Lista pentru script. Acesta e rezultatul pe care îl vezi și
-- îl descarci ca CSV.
-- CE TREBUIE SĂ VEZI: fiecare rând cu un `jeton` de 32 de caractere.
-- Dacă vreun `jeton` e gol, oprește-te și spune-mi.
-- ─────────────────────────────────────────────────────────────────────
select
    l.email,
    l.nume,
    j.jeton,
    l.cont_din,
    l.profil_complet,
    l.pe_site,
    l.zile_de_la_logare
  from lot_sondaj l
  left join public.sondaj_jetoane j on j.user_id = l.user_id
 order by l.profil_complet desc, l.cont_din, l.email;
