-- =====================================================================
-- 3-pagina-din-email.sql — sondajul „de ce sunt inactivi”, pasul (c)
--
-- LA CE FOLOSEȘTE
-- Pasul (c) din NOTES: emailul (pasul d) duce la o pagină publică,
-- `apartamentual.ro/sondaj.html?j=<jeton>`. Omul NU trebuie să se logheze
-- (inactivii rar își mai știu parola). Jetonul spune baza cine e, fără ca
-- emailul lui să apară în adresă.
--
-- CE FACE
--   Bloc 1. Lărgește CHECK-ul pe `sursa`: acum 'site' SAU 'email'.
--   Bloc 2. Tabela `sondaj_jetoane`: un jeton pe cont (32 de caractere
--           aleatoare). Închisă complet: nimeni din site n-o poate citi.
--   Bloc 3. Funcția `sondaj_email_stare(jeton)`: pagina întreabă „e bun
--           linkul? a răspuns deja?”. Primește 'deschis', 'deja' sau
--           'invalid'. Notează și prima deschidere (`deschis_la`), ca să
--           știm câți au deschis linkul, nu doar câți au răspuns.
--   Bloc 4. Funcția `sondaj_email_salveaza(jeton, ...)`: salvează
--           răspunsul DUPĂ FIECARE PAS (cine pleacă la jumătate lasă ce a
--           apucat să aleagă, cu `stare = 'inchis'`). La ultimul pas,
--           `stare = 'terminat'`, și de atunci rândul nu se mai schimbă.
--   Bloc 5. Un jeton de probă pe contul tău, ca să încerci pagina.
--   Bloc 6. Control.
--
-- REGULI (le aplică funcția din blocul 4)
--   · fără rând încă           → rând nou, `sursa = 'email'`
--   · rând 'inchis' de pe site → îl înlocuiește (a închis caseta, dar
--                                 acum a vrut să răspundă din email)
--   · rând 'inchis' din email  → îl completează (pasul următor)
--   · rând 'terminat' (oricare)→ nu se atinge; pagina spune „ai răspuns”
--
-- CE NU FACE
--   · Nu creează jetoanele pentru lista din email: asta e pasul (d),
--     împreună cu lista citită cu ochiul.
--   · Nu atinge politicile, drepturile sau rândurile existente din
--     `sondaj_raspunsuri`. Caseta de pe site merge exact ca acum.
--
-- RISC
-- Mic. Nu atinge `profiles`, plăți sau alte tabele. Cine are un jeton
-- poate scrie DOAR rândul contului acelui jeton, și doar până la
-- „terminat”. Jetonul are 128 de biți aleatori: nu se poate ghici.
-- Cine primește linkul de la destinatar (forward) poate răspunde în
-- numele lui; se vede ca răspuns de pe email, nu e periculos.
--
-- Plasă de întoarcere (rândurile din sondaj rămân):
--   drop function if exists public.sondaj_email_salveaza(text, text, text, text[], text, text, boolean, text);
--   drop function if exists public.sondaj_email_stare(text);
--   drop table if exists public.sondaj_jetoane;
--   (CHECK-ul pe `sursa` poate rămâne lărgit; nu strică nimic.)
--
-- ⚠️ SE RULEAZĂ ÎNTREG, DINTR-UN SINGUR "Run". La final, un singur control.
-- ⚠️ După proba pe contul tău, rulează curățenia de la finalul fișierului
--    (altfel răspunsul tău de probă rămâne printre cele reale).
-- =====================================================================


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 1. `sursa` poate fi și 'email'.
-- CHECK-ul pus în scriptul 1 (pe coloană, fără nume) primește de la
-- Postgres numele `sondaj_raspunsuri_sursa_check`. Îl scoatem și îl
-- punem la loc, cu nume explicit, lărgit.
-- ─────────────────────────────────────────────────────────────────────
alter table public.sondaj_raspunsuri
    drop constraint if exists sondaj_raspunsuri_sursa_check;

alter table public.sondaj_raspunsuri
    add constraint sondaj_raspunsuri_sursa_check
    check (sursa in ('site', 'email'));


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 2. Jetoanele. Un cont = un jeton (`unique`). Dacă un cont e
-- șters, jetonul dispare cu el.
-- Fără nicio politică și fără niciun drept: pentru site tabela nu există.
-- Doar funcțiile din blocurile 3 și 4 (security definer) se uită în ea.
-- ─────────────────────────────────────────────────────────────────────
create table if not exists public.sondaj_jetoane (
    jeton       text primary key
                default replace(gen_random_uuid()::text, '-', ''),
    user_id     uuid not null unique
                references auth.users(id) on delete cascade,
    created_at  timestamptz not null default now(),
    -- prima dată când s-a deschis pagina cu acest jeton (NULL = niciodată)
    deschis_la  timestamptz
);

alter table public.sondaj_jetoane enable row level security;

revoke all on public.sondaj_jetoane from public, anon, authenticated;


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 3. „E bun linkul?” Întoarce doar un cuvânt: nici nume, nici email.
--   'deschis' = jeton bun, încă n-a terminat sondajul → arată întrebările
--   'deja'    = jeton bun, a terminat deja (pe site sau din email)
--   'invalid' = jeton necunoscut
-- ─────────────────────────────────────────────────────────────────────
create or replace function public.sondaj_email_stare(p_jeton text)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
    v_user uuid;
begin
    update public.sondaj_jetoane
       set deschis_la = coalesce(deschis_la, now())
     where jeton = p_jeton
    returning user_id into v_user;

    if v_user is null then
        return 'invalid';
    end if;

    if exists (select 1 from public.sondaj_raspunsuri
                where user_id = v_user and stare = 'terminat') then
        return 'deja';
    end if;

    return 'deschis';
end;
$$;

revoke all on function public.sondaj_email_stare(text) from public;
grant execute on function public.sondaj_email_stare(text) to anon, authenticated;


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 4. Salvarea. Pagina o cheamă după fiecare pas, cu TOT ce s-a
-- ales până atunci (nu doar pasul curent), deci fiecare apel înlocuiește
-- rândul întreg. `tip_public` e mereu 'inactiv' (are cont).
-- Limitele de lungime le verifică tot tabela (CHECK-urile din scriptul 1).
-- Întoarce 'salvat', 'deja' sau 'invalid'.
-- ─────────────────────────────────────────────────────────────────────
create or replace function public.sondaj_email_salveaza(
    p_jeton           text,
    p_stare           text,
    p_motiv           text,
    p_piedici         text[],
    p_intrebare_text  text,
    p_raspuns_text    text,
    p_vrea_telefon    boolean,
    p_telefon         text
)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
    v_user  uuid;
    v_stare text;
begin
    if p_stare is null or p_stare not in ('terminat', 'inchis') then
        return 'invalid';
    end if;

    select user_id into v_user
      from public.sondaj_jetoane
     where jeton = p_jeton;

    if v_user is null then
        return 'invalid';
    end if;

    -- rândul existent al contului (cel mult unul, index unic)
    select stare into v_stare
      from public.sondaj_raspunsuri
     where user_id = v_user
       for update;

    if found then
        if v_stare = 'terminat' then
            return 'deja';
        end if;

        update public.sondaj_raspunsuri
           set sursa          = 'email',
               tip_public     = 'inactiv',
               stare          = p_stare,
               motiv          = p_motiv,
               piedici        = p_piedici,
               intrebare_text = p_intrebare_text,
               raspuns_text   = p_raspuns_text,
               vrea_telefon   = p_vrea_telefon,
               telefon        = p_telefon,
               pagina         = '/sondaj.html'
         where user_id = v_user;
    else
        insert into public.sondaj_raspunsuri
               (user_id, tip_public, sursa, stare, motiv, piedici,
                intrebare_text, raspuns_text, vrea_telefon, telefon, pagina)
        values (v_user, 'inactiv', 'email', p_stare, p_motiv, p_piedici,
                p_intrebare_text, p_raspuns_text, p_vrea_telefon, p_telefon,
                '/sondaj.html');
    end if;

    return 'salvat';
end;
$$;

revoke all on function public.sondaj_email_salveaza(text, text, text, text[], text, text, boolean, text) from public;
grant execute on function public.sondaj_email_salveaza(text, text, text, text[], text, text, boolean, text) to anon, authenticated;


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 5. Jeton de probă pe contul tău (Lucian). Linkul complet apare în
-- control, la „link proba”. Dacă rulezi scriptul de două ori, jetonul
-- rămâne același (`on conflict do nothing`).
-- ─────────────────────────────────────────────────────────────────────
insert into public.sondaj_jetoane (user_id)
values ('2eeda07d-6255-4f6b-a294-0369bcf24bde')
on conflict (user_id) do nothing;


-- ─────────────────────────────────────────────────────────────────────
-- BLOC 6. CONTROL (un singur rezultat, coloana `sectiune`).
--
-- CE TREBUIE SĂ VEZI:
--   · check sursa      | CHECK ((sursa = ANY (ARRAY['site'::text, 'email'::text])))
--   · rls jetoane      | pornit
--   · drept jetoane    | NICIUN rând
--   · functie          | sondaj_email_stare: anon DA, authenticated DA
--   · functie          | sondaj_email_salveaza: anon DA, authenticated DA
--   · link proba       | https://apartamentual.ro/sondaj.html?j=<32 de caractere>
-- Dacă apare vreun rând „drept jetoane”, oprește-te și spune-mi.
-- ─────────────────────────────────────────────────────────────────────
select 'check sursa' as sectiune,
       pg_get_constraintdef(oid) as detaliu
  from pg_constraint
 where conrelid = 'public.sondaj_raspunsuri'::regclass
   and conname  = 'sondaj_raspunsuri_sursa_check'

union all
select 'rls jetoane',
       case when c.relrowsecurity then 'pornit' else '⚠️ OPRIT' end
  from pg_class c
 where c.oid = 'public.sondaj_jetoane'::regclass

union all
select 'drept jetoane',
       grantee || ' / ' || privilege_type
  from information_schema.role_table_grants
 where table_schema = 'public' and table_name = 'sondaj_jetoane'
   and grantee in ('anon', 'authenticated', 'PUBLIC')

union all
select 'functie',
       'sondaj_email_stare: anon '
       || case when has_function_privilege('anon', 'public.sondaj_email_stare(text)', 'execute') then 'DA' else '⚠️ NU' end
       || ', authenticated '
       || case when has_function_privilege('authenticated', 'public.sondaj_email_stare(text)', 'execute') then 'DA' else '⚠️ NU' end

union all
select 'functie',
       'sondaj_email_salveaza: anon '
       || case when has_function_privilege('anon', 'public.sondaj_email_salveaza(text, text, text, text[], text, text, boolean, text)', 'execute') then 'DA' else '⚠️ NU' end
       || ', authenticated '
       || case when has_function_privilege('authenticated', 'public.sondaj_email_salveaza(text, text, text, text[], text, text, boolean, text)', 'execute') then 'DA' else '⚠️ NU' end

union all
select 'link proba',
       'https://apartamentual.ro/sondaj.html?j=' || jeton
  from public.sondaj_jetoane
 where user_id = '2eeda07d-6255-4f6b-a294-0369bcf24bde';


-- =====================================================================
-- CURĂȚENIA DUPĂ PROBĂ (NU face parte din Run-ul de mai sus).
-- După ce ai încercat pagina, copiază cele două linii de mai jos într-o
-- interogare nouă, FĂRĂ `-- ` din față, și rulează-le. Șterg răspunsul
-- tău de probă și jetonul de probă.
-- (Dacă vrei să mai vezi caseta pe site, mai e și cheia din browser,
--  vezi HANDOFF.)
--
-- delete from public.sondaj_raspunsuri where user_id = '2eeda07d-6255-4f6b-a294-0369bcf24bde';
-- delete from public.sondaj_jetoane    where user_id = '2eeda07d-6255-4f6b-a294-0369bcf24bde';
-- =====================================================================
