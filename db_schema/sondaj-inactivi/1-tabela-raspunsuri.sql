-- =====================================================================
-- 1-tabela-raspunsuri.sql — sondajul „de ce sunt inactivi oamenii”
--
-- LA CE FOLOSEȘTE
-- Pasul (a) din NOTES (15 dec.): locul unde se salvează răspunsurile la
-- caseta „Lucian și Liviu au o întrebare scurtă pentru tine”.
-- Două publicuri scriu aici:
--   · nelogat  → 1 întrebare cu variante + 1 text opțional
--   · inactiv  → logat fără grup: motiv, piedici (max 2), text, telefon
-- Membrii din grupuri nu văd caseta deloc (asta e treaba JS-ului).
--
-- CE FACE
--   Bloc 1. Tabela `sondaj_raspunsuri`, cu RLS pornit.
--   Bloc 2. Drepturi: TOATE luate de la anon/authenticated (tabelele noi
--           vin cu drepturi depline), apoi dat înapoi DOAR INSERT, și doar
--           pe coloanele pe care le completează pagina. Fără SELECT,
--           UPDATE, DELETE: din site nimeni nu poate citi răspunsurile,
--           nici pe ale lui. Le citești tu din SQL Editor.
--   Bloc 3. Două politici de INSERT: nelogatul scrie fără cont, logatul
--           scrie doar sub contul lui.
--   Bloc 4. Funcția `sondaj_raspuns_dat()`: îi spune paginii „ai răspuns
--           deja / ai închis caseta”, fără să-i arate rândul. Așa „văzut”
--           pentru logați stă în bază (merge pe orice dispozitiv).
--           Pentru nelogați „văzut” stă în localStorage, în browser.
--   Bloc 5. Control.
--
-- „VĂZUT” = UN RÂND. Și cine apasă × (fără să răspundă la tot) lasă un
-- rând, cu `stare = 'inchis'` și ce apucase să aleagă. Un cont are cel
-- mult un rând (index unic): caseta nu mai apare niciodată după aceea.
--
-- CE NU FACE ÎNCĂ
--   · Linkul din email cu jeton per destinatar: pasul (c), alt script.
--     Atunci se adaugă coloana pentru jeton și `sursa = 'email'`.
--   · Nicio pagină de admin pentru citire: deocamdată din SQL Editor.
--
-- RISC
-- Mic. Tabelă nouă, nu atinge nimic existent (nici `profiles`, nici
-- plăți, nici politicile altor tabele). Singura ușă deschisă: oricine are
-- cheia anonimă (e publică, stă în pagină) poate INSERA rânduri, deci
-- teoretic poate umple tabela cu gunoi. Limitele de lungime de mai jos
-- țin rândurile mici; dacă apare spam, se închide cu o linie.
-- ⚠️ Telefonul e dată personală: stă aici, necitibil din site.
--
-- Plasă de întoarcere (șterge tot ce face scriptul, cu tot cu răspunsuri):
--   drop function if exists public.sondaj_raspuns_dat();
--   drop table if exists public.sondaj_raspunsuri;
--
-- ⚠️ SE RULEAZĂ ÎNTREG, DINTR-UN SINGUR "Run". La final, un singur control.
-- =====================================================================


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 1. Tabela.
-- Variantele alese se salvează ca text întreg („Nu am găsit un grup…”),
-- ca să le poți citi direct în SQL Editor. Nu le verific față de o listă:
-- dacă schimbăm o formulare în pagină, nu trebuie SQL nou.
-- ─────────────────────────────────────────────────────────────────────
create table if not exists public.sondaj_raspunsuri (
    id              uuid primary key default gen_random_uuid(),
    created_at      timestamptz not null default now(),

    -- cine: NULL la nelogați. Dacă un cont e șters, răspunsul rămâne,
    -- fără nume (set null).
    user_id         uuid default auth.uid()
                    references auth.users(id) on delete set null,

    -- ce casetă a văzut: 'nelogat' sau 'inactiv' (logat fără grup)
    tip_public      text not null
                    check (tip_public in ('nelogat', 'inactiv')),

    -- de unde a venit: azi doar 'site'; 'email' intră la pasul (c)
    sursa           text not null default 'site'
                    check (sursa in ('site')),

    -- 'terminat' = a ajuns la „Mulțumim!”; 'inchis' = a apăsat × pe drum
    stare           text not null
                    check (stare in ('terminat', 'inchis')),

    -- întrebarea 1, la ambele publicuri („ce te-a adus / ce te-a făcut curios”)
    motiv           text check (char_length(motiv) <= 300),

    -- întrebarea 2 la inactivi: „ce te-a oprit”, cel mult două variante
    piedici         text[] check (
                        cardinality(piedici) <= 2
                        and char_length(array_to_string(piedici, '|')) <= 600
                    ),

    -- textul liber: întrebarea afișată (diferă după piedici) + răspunsul
    intrebare_text  text check (char_length(intrebare_text) <= 300),
    raspuns_text    text check (char_length(raspuns_text) <= 3000),

    -- ultima întrebare la inactivi: „vorbim 15 minute la telefon?”
    -- NULL = n-a ajuns acolo / a sărit; false = „Nu, mulțumesc”
    vrea_telefon    boolean,
    telefon         text check (char_length(telefon) <= 40),

    -- pe ce pagină a apărut caseta (ex. '/', '/terenuri.html')
    pagina          text check (char_length(pagina) <= 200),

    -- nelogatul nu are cont; logatul (inactiv) are mereu
    constraint sondaj_public_potrivit_cu_contul check (
        (tip_public = 'nelogat' and user_id is null)
        or (tip_public = 'inactiv' and user_id is not null)
    )
);

-- un cont = cel mult un rând (după el caseta nu mai apare)
create unique index if not exists sondaj_raspunsuri_un_rand_pe_cont
    on public.sondaj_raspunsuri (user_id)
    where user_id is not null;

alter table public.sondaj_raspunsuri enable row level security;


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 2. Drepturi.
-- Întâi luăm TOT (și de la `public`, care NU acoperă `authenticated`,
-- deci le numim pe toate trei). Apoi dăm înapoi doar INSERT, pe coloane:
-- `id` și `created_at` nu le poate trimite pagina (nu poate falsifica
-- data). Fără SELECT: în JS, insertul se face FĂRĂ `.select()` după el,
-- altfel cererea crapă.
-- ─────────────────────────────────────────────────────────────────────
revoke all on public.sondaj_raspunsuri from public, anon, authenticated;

grant insert (user_id, tip_public, sursa, stare, motiv, piedici,
              intrebare_text, raspuns_text, vrea_telefon, telefon, pagina)
    on public.sondaj_raspunsuri to anon, authenticated;


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 3. Politicile de INSERT (fără ele, RLS-ul refuză tot).
--   · anon: doar rânduri de nelogat, fără cont.
--   · authenticated: doar sub contul propriu, doar ca 'inactiv'.
--     (Faptul că n-are grup îl verifică pagina; aici nu complic.)
-- ─────────────────────────────────────────────────────────────────────
drop policy if exists sondaj_insert_nelogat on public.sondaj_raspunsuri;
create policy sondaj_insert_nelogat on public.sondaj_raspunsuri
    for insert to anon
    with check (tip_public = 'nelogat' and user_id is null);

drop policy if exists sondaj_insert_logat on public.sondaj_raspunsuri;
create policy sondaj_insert_logat on public.sondaj_raspunsuri
    for insert to authenticated
    with check (tip_public = 'inactiv' and user_id = (select auth.uid()));


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 4. „Am răspuns deja?” pentru logați.
-- Întoarce doar true/false despre contul care întreabă. Rulează cu
-- drepturile proprietarului (security definer), ca să poată vedea tabela
-- pe care logatul n-o poate citi. Nu primește parametri: nu poți întreba
-- despre altcineva.
-- ⚠️ În SQL Editor întoarce mereu false (acolo nu ești logat, auth.uid()
-- e NULL). Proba reală e din pagină.
-- ─────────────────────────────────────────────────────────────────────
create or replace function public.sondaj_raspuns_dat()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select exists (
        select 1
          from public.sondaj_raspunsuri
         where user_id = auth.uid()
    );
$$;

revoke all on function public.sondaj_raspuns_dat() from public, anon;
grant execute on function public.sondaj_raspuns_dat() to authenticated;


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 5. CONTROL (un singur rezultat, coloana `sectiune`).
--
-- CE TREBUIE SĂ VEZI:
--   · rls                 | pornit
--   · drept tabelă        | NICIUN rând (drepturile pe toată tabela au
--                           fost luate; rămân doar cele pe coloane)
--   · drept coloane       | anon / INSERT pe 11 coloane
--                           authenticated / INSERT pe 11 coloane
--                           (nimic altceva: niciun SELECT, UPDATE)
--   · politica            | sondaj_insert_nelogat / INSERT / {anon}
--   · politica            | sondaj_insert_logat / INSERT / {authenticated}
--   · functie             | sondaj_raspuns_dat: anon NU, authenticated DA
--   · randuri             | 0
-- Dacă apare vreun rând „drept tabelă”, sau vreun SELECT/UPDATE la
-- „drept coloane”, oprește-te și spune-mi.
-- ─────────────────────────────────────────────────────────────────────
select 'rls' as sectiune,
       case when c.relrowsecurity then 'pornit' else '⚠️ OPRIT' end as detaliu
  from pg_class c
 where c.oid = 'public.sondaj_raspunsuri'::regclass

union all
select 'drept tabelă',
       grantee || ' / ' || privilege_type
  from information_schema.role_table_grants
 where table_schema = 'public' and table_name = 'sondaj_raspunsuri'
   and grantee in ('anon', 'authenticated', 'PUBLIC')

union all
select 'drept coloane',
       grantee || ' / ' || privilege_type || ' pe '
       || count(*)::text || ' coloane'
  from information_schema.column_privileges
 where table_schema = 'public' and table_name = 'sondaj_raspunsuri'
   and grantee in ('anon', 'authenticated', 'PUBLIC')
 group by grantee, privilege_type

union all
select 'politica',
       policyname::text || ' / ' || cmd::text || ' / ' || roles::text
  from pg_policies
 where schemaname = 'public' and tablename = 'sondaj_raspunsuri'

union all
select 'functie',
       'sondaj_raspuns_dat: anon '
       || case when has_function_privilege('anon', 'public.sondaj_raspuns_dat()', 'execute') then '⚠️ DA' else 'NU' end
       || ', authenticated '
       || case when has_function_privilege('authenticated', 'public.sondaj_raspuns_dat()', 'execute') then 'DA' else '⚠️ NU' end

union all
select 'randuri', count(*)::text
  from public.sondaj_raspunsuri;
