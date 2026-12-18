-- =====================================================================
-- 2-citeste-raspunsurile.sql — răspunsurile la sondaj, de citit
--
-- LA CE FOLOSEȘTE
-- Din site răspunsurile nu se pot citi (nimeni nu are SELECT pe tabelă).
-- Le citești de aici, din SQL Editor, oricând vrei.
--
-- CE FACE
-- Doar citește. Nu schimbă nimic, se poate rula de câte ori vrei.
-- Cele mai noi primele. La nelogați numele și emailul sunt goale (n-au
-- cont). Rândurile cu „DA” la telefon sunt oamenii de sunat.
--
-- Legătura cu profilul e pe `profiles.user_id` (nu `profiles.id`).
-- =====================================================================

select r.created_at::date                                     as ziua,
       r.tip_public                                           as cine,
       r.sursa,                                               -- 'site' sau 'email' (pasul c)
       r.stare,
       trim(coalesce(p.first_name, '') || ' '
            || coalesce(p.last_name, ''))                     as nume,
       coalesce(u.email, '')                                  as email,
       r.motiv,
       array_to_string(r.piedici, ' | ')                      as ce_l_a_oprit,
       r.intrebare_text,
       r.raspuns_text,
       case r.vrea_telefon when true  then 'DA'
                           when false then 'nu'
                           else '' end                        as telefon_15_min,
       coalesce(r.telefon, '')                                as telefon,
       r.pagina
  from public.sondaj_raspunsuri r
  left join auth.users      u on u.id      = r.user_id
  left join public.profiles p on p.user_id = r.user_id
 order by r.created_at desc;
