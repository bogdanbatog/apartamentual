-- ═══════════════════════════════════════════════════════════════════════════
-- OPRIREA EMAILULUI DE SEARĂ CU ANUNȚURILE GRUPURILOR
-- 13 decembrie 2026 — decizia lui Lucian
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Ce face: scoate din pg_cron sarcina `digest-anunturi-grup`, programată în
-- `2-programare.sql`, care chema din oră în oră edge function-ul cu același
-- nume (emailul pleca la 19:05, ora României).
--
-- De ce: anunțurile au ieșit din pagina grupului (capitolul „Comunicarea").
-- Grupurile reale vorbesc pe WhatsApp, iar emailul nu-l folosea nimeni.
--
-- Ce NU face (dinadins):
--   • NU șterge tabela `grup_anunturi` și nici ce e scris în ea.
--   • NU șterge edge function-ul `digest-anunturi-grup` (rămâne deployat,
--     dar nu-l mai cheamă nimeni; fără antetul `x-cron-secret` refuză oricum).
--   • NU atinge coloana `email_anunturi_grup` din profiluri.
--   • NU atinge celelalte sarcini cron (digestul de terenuri, jobid 2, și
--     emailul de bun venit, jobid 3, merg mai departe).
--
-- Cum se rulează: tot fișierul deodată, în Supabase SQL Editor.
-- Editorul arată doar rezultatul ULTIMEI interogări: aceea e verificarea.
--
-- Dacă vreodată vrem emailul înapoi: se rulează din nou PASUL 2 din
-- `2-programare.sql` (cu secretul din `cron.job` al celorlalte sarcini).
-- ═══════════════════════════════════════════════════════════════════════════


-- ── PASUL 1 — Oprirea ──────────────────────────────────────────────────────
-- Scoate sarcina după nume. Dacă nu există (a fost deja scoasă), dă eroare
-- „could not find valid entry for job"; asta înseamnă doar că e deja oprită.
select cron.unschedule('digest-anunturi-grup');


-- ── PASUL 2 — Verificarea (rezultatul pe care îl vezi) ─────────────────────
-- Toate sarcinile cron rămase. Corect: `digest-anunturi-grup` NU mai apare;
-- celelalte (digestul de terenuri, emailul de bun venit) sunt încă acolo,
-- cu `active = true`.
select jobid, jobname, schedule, active
from cron.job
order by jobid;
