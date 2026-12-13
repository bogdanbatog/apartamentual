-- ═══════════════════════════════════════════════════════════════════════════
-- COLOANA „CREDIT SAU TRANȘE” ÎN PREFERINȚELE MEMBRILOR
-- 13 decembrie 2026. Se rulează DUPĂ `1-diagnostic.sql`, doar dacă
-- diagnosticul a arătat politicile bune.
--
-- CE FACE. Adaugă în `grup_membru_preferinte` coloana `mod_plata`: cum își
-- plătește omul partea din construcție. Vine din Excel-ul grupurilor reale
-- (Robert, „Blocul potrivit”): pe lângă camere, suprafață și cash pentru
-- teren, grupul vrea să știe cine merge pe credit și cine plătește pe tranșe.
--
-- CE NU FACE. Nu schimbă nicio politică RLS și nu dă drepturi noi. Dreptul
-- de UPDATE e dat pe TOATĂ tabela (`grant ... on grup_membru_preferinte to
-- authenticated`, din `organizare-apartamente/1-...sql`), deci acoperă și
-- coloana nouă. (Altfel decât la `profiles`, unde UPDATE e pe listă de
-- coloane și fiecare coloană nouă cere GRANT propriu.)
--
-- VALORILE, listă închisă (decizia lui Lucian, 13 dec.):
--   'credit'     = credit bancar
--   'transe'     = tranșe din bani proprii
--   'combinat'   = tranșe din bani proprii, apoi credit (sau invers)
--   'nu_stiu'    = încă nu știe
--   NULL         = necompletat
-- Aici e pusă ca `check`, altfel decât `etaj`: lista e scurtă și nu se va
-- lungi, iar o valoare scrisă greșit ar apărea în tabelul grupului ca text
-- ciudat, nu doar ca o preferință nenumărată.
--
-- Se poate rula de două ori fără pagubă (`if not exists`).
-- ═══════════════════════════════════════════════════════════════════════════

-- ── BLOC 1 — Coloana ──────────────────────────────────────────────────────
alter table public.grup_membru_preferinte
    add column if not exists mod_plata text;

comment on column public.grup_membru_preferinte.mod_plata is
    'Cum își plătește omul partea din construcție: credit (bancar), transe (din bani proprii), combinat, nu_stiu. NULL = necompletat. Afișat în tabelul de membri din pagina grupului (grup-details.html). Adăugată 13 dec. 2026.';


-- ── BLOC 2 — Lista închisă de valori ──────────────────────────────────────
do $$
begin
    if not exists (select 1 from pg_constraint
                    where conname = 'grup_membru_preferinte_mod_plata_check') then
        alter table public.grup_membru_preferinte
            add constraint grup_membru_preferinte_mod_plata_check
            check (mod_plata is null
                   or mod_plata in ('credit', 'transe', 'combinat', 'nu_stiu'));
    end if;
end $$;


-- ── BLOC 3 — VERIFICARE (nu schimbă nimic) ────────────────────────────────
-- Rezultat bun: un rând cu `mod_plata | text | da` și constrângerea găsită.
select c.column_name                                   as coloana,
       c.data_type                                     as tip,
       case when exists (select 1 from pg_constraint
                          where conname = 'grup_membru_preferinte_mod_plata_check')
            then 'da' else '⚠️ NU' end                 as are_lista_inchisa
  from information_schema.columns c
 where c.table_schema = 'public'
   and c.table_name = 'grup_membru_preferinte'
   and c.column_name = 'mod_plata';
