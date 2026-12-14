-- ═══════════════════════════════════════════════════════════════════════════
-- 👍 / 👎 PE TERENURILE UNUI GRUP, CU COMENTARIU OPȚIONAL
-- Tabela nouă `grup_teren_voturi` + RLS + drepturi + verificare.
-- 14 decembrie 2026 — pasul 3 din planul paginii de grup (NOTES.md, 13 dec.)
--
-- DE CE. Pe WhatsApp, grupurile își trimit un teren și întreabă „cine e
-- interesat?”. Răspunsurile se pierd în fir. Pe cardul terenului din pagina
-- grupului, fiecare membru pune 👍 sau 👎 și, dacă vrea, o frază („prea
-- scump”, „am fost, arată bine”). Toți membrii văd cine a votat ce.
--
-- REGULILE (puse în bază, nu doar în pagină):
--   · un om = un vot pe un teren, într-un grup (cheia primară o garantează);
--     își poate schimba votul sau îl poate retrage;
--   · votează doar MEMBRII ACTIVI ai grupului și fondatorul;
--   · se votează doar terenuri SALVATE DE GRUP (`terenuri_likes_grupuri`);
--   · citesc voturile: membrii activi, fondatorul, superadminii. Un om logat
--     din afara grupului NU le vede (comentariile pot fi despre bani);
--   · superadminul doar citește, nu votează;
--   · cine iese din grup nu-și mai poate schimba votul vechi (spre deosebire
--     de `grup_membru_preferinte`, unde asta a rămas nereparat).
--
-- ⚠️ Rulează blocurile pe rând (1, 2, 3, 4, 5). Blocul 5 doar citește.
-- ⚠️ Când selectezi cu mouse-ul un bloc `do $$`, pornește de la `do $$`.
-- ═══════════════════════════════════════════════════════════════════════════


-- ───────────────────────────────────────────────────────────────────────────
-- BLOC 1 — Tabela
-- ───────────────────────────────────────────────────────────────────────────
-- `vot` e +1 (👍) sau -1 (👎). Fără „neutru”: cine n-are părere nu votează.
-- `comentariu` e opțional și scurt (max 500 de caractere): e o frază lângă
-- vot, nu o discuție. Discuția lungă rămâne în jurnalul din „Împărțirea
-- apartamentelor”.

create table if not exists public.grup_teren_voturi (
    grup_id     uuid        not null references public.grupuri(id)  on delete cascade,
    teren_id    uuid        not null references public.terenuri(id) on delete cascade,
    user_id     uuid        not null references auth.users(id)      on delete cascade,
    vot         smallint    not null check (vot in (1, -1)),
    comentariu  text        check (comentariu is null or char_length(comentariu) <= 500),
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now(),
    primary key (grup_id, teren_id, user_id)
);

comment on table public.grup_teren_voturi is
    '👍 / 👎 al fiecărui membru pe terenurile salvate de grupul lui, cu o frază opțională. Un vot pe om, pe teren, pe grup. Îl văd doar membrii grupului, fondatorul și superadminii. Pornit 14 dec. 2026, după cum lucrează grupurile pe WhatsApp („cine e interesat?”).';


-- ───────────────────────────────────────────────────────────────────────────
-- BLOC 2 — Ora schimbării se pune de bază
-- ───────────────────────────────────────────────────────────────────────────
-- Pagina nu trimite `updated_at`: un calculator cu ceasul greșit ar scrie o
-- oră falsă. La fiecare modificare, baza pune singură ora.

create or replace function public.grup_teren_voturi_ora()
returns trigger
language plpgsql
as $$
begin
    new.updated_at := now();
    return new;
end;
$$;

drop trigger if exists grup_teren_voturi_ora on public.grup_teren_voturi;
create trigger grup_teren_voturi_ora
    before update on public.grup_teren_voturi
    for each row execute function public.grup_teren_voturi_ora();


-- ───────────────────────────────────────────────────────────────────────────
-- BLOC 3 — Cine vede și cine scrie (RLS)
-- ───────────────────────────────────────────────────────────────────────────
-- Aceeași formă ca la tabelul cu membrii (`grup_membru_preferinte`):
-- „membru activ SAU fondator”. Superadminul are o politică separată, doar de
-- citire.

alter table public.grup_teren_voturi enable row level security;

-- Citire: membrii activi și fondatorul grupului
drop policy if exists gtv_select_membri on public.grup_teren_voturi;
create policy gtv_select_membri on public.grup_teren_voturi
    for select to authenticated
    using (
        exists (select 1 from public.grup_membri m
                 where m.grup_id = grup_teren_voturi.grup_id
                   and m.user_id = auth.uid()
                   and m.status::text = 'activ')
        or exists (select 1 from public.grupuri g
                    where g.id = grup_teren_voturi.grup_id
                      and g.admin_id = auth.uid())
    );

-- Citire: superadminii (ca la celelalte tabele ale grupului)
drop policy if exists gtv_select_superadmin on public.grup_teren_voturi;
create policy gtv_select_superadmin on public.grup_teren_voturi
    for select to authenticated
    using ((select public.is_super_admin()));

-- Vot nou: doar pe numele tău, doar dacă ești în grup, doar pe un teren
-- salvat de grup
drop policy if exists gtv_insert_propriu on public.grup_teren_voturi;
create policy gtv_insert_propriu on public.grup_teren_voturi
    for insert to authenticated
    with check (
        user_id = auth.uid()
        and (
            exists (select 1 from public.grup_membri m
                     where m.grup_id = grup_teren_voturi.grup_id
                       and m.user_id = auth.uid()
                       and m.status::text = 'activ')
            or exists (select 1 from public.grupuri g
                        where g.id = grup_teren_voturi.grup_id
                          and g.admin_id = auth.uid())
        )
        and exists (select 1 from public.terenuri_likes_grupuri l
                     where l.grup_id = grup_teren_voturi.grup_id
                       and l.teren_id = grup_teren_voturi.teren_id)
    );

-- Schimbarea votului: doar al tău și doar cât ești încă în grup
drop policy if exists gtv_update_propriu on public.grup_teren_voturi;
create policy gtv_update_propriu on public.grup_teren_voturi
    for update to authenticated
    using (
        user_id = auth.uid()
        and (
            exists (select 1 from public.grup_membri m
                     where m.grup_id = grup_teren_voturi.grup_id
                       and m.user_id = auth.uid()
                       and m.status::text = 'activ')
            or exists (select 1 from public.grupuri g
                        where g.id = grup_teren_voturi.grup_id
                          and g.admin_id = auth.uid())
        )
    )
    with check (user_id = auth.uid());

-- Retragerea votului: la fel
drop policy if exists gtv_delete_propriu on public.grup_teren_voturi;
create policy gtv_delete_propriu on public.grup_teren_voturi
    for delete to authenticated
    using (
        user_id = auth.uid()
        and (
            exists (select 1 from public.grup_membri m
                     where m.grup_id = grup_teren_voturi.grup_id
                       and m.user_id = auth.uid()
                       and m.status::text = 'activ')
            or exists (select 1 from public.grupuri g
                        where g.id = grup_teren_voturi.grup_id
                          and g.admin_id = auth.uid())
        )
    );


-- ───────────────────────────────────────────────────────────────────────────
-- BLOC 4 — Drepturile pe tabelă
-- ───────────────────────────────────────────────────────────────────────────
-- ⚠️ În Supabase, tabelele noi vin cu TOATE drepturile date lui `anon` și
--    `authenticated`, inclusiv TRUNCATE, pe care RLS nu-l oprește. De aceea
--    întâi se ia tot (și de la `authenticated`, care e rol separat de
--    `public`), apoi se dă înapoi doar ce trebuie. `anon` nu primește nimic.

revoke all on public.grup_teren_voturi from anon, public, authenticated;
grant select, insert, update, delete on public.grup_teren_voturi to authenticated;


-- ───────────────────────────────────────────────────────────────────────────
-- BLOC 5 — VERIFICARE (doar citește, nu schimbă nimic)
-- ───────────────────────────────────────────────────────────────────────────
-- CE TREBUIE SĂ VEZI:
--   · 1-rls: 'RLS pornit'
--   · 2-politica: 5 rânduri (gtv_select_membri, gtv_select_superadmin,
--     gtv_insert_propriu, gtv_update_propriu, gtv_delete_propriu)
--   · 3-drepturi: DOAR `authenticated`, cu DELETE, INSERT, SELECT, UPDATE.
--     Dacă apare `anon` sau TRUNCATE, blocul 4 nu s-a rulat.
--   · 4-trigger: grup_teren_voturi_ora
--   · 5-randuri: 0 rânduri
--
-- ⚠️ Asta arată că tabela ARATĂ bine. Proba că RLS-ul chiar refuză se dă din
--    pagină: logat ca membru (votezi), logat din afara grupului (nu vezi
--    nimic), plus un curl cu cheia anonimă (listă goală sau eroare).

select '1-rls' as sectiune,
       case when c.relrowsecurity then 'RLS pornit' else '⚠️ RLS OPRIT' end as ce,
       '' as detalii
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relname = 'grup_teren_voturi'

union all

select '2-politica',
       p.policyname || ' (' || p.cmd || ')',
       ''
  from pg_policies p
 where p.schemaname = 'public' and p.tablename = 'grup_teren_voturi'

union all

select '3-drepturi',
       g.grantee,
       string_agg(g.privilege_type, ', ' order by g.privilege_type)
  from information_schema.role_table_grants g
 where g.table_schema = 'public' and g.table_name = 'grup_teren_voturi'
   and g.grantee in ('anon', 'authenticated', 'public', 'PUBLIC')
 group by g.grantee

union all

select '4-trigger', t.tgname::text, ''
  from pg_trigger t
 where t.tgrelid = 'public.grup_teren_voturi'::regclass and not t.tgisinternal

union all

select '5-randuri', count(*)::text || ' rânduri', ''
  from public.grup_teren_voturi

order by 1, 2;
