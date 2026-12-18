# Emailul cu sondajul „de ce sunt inactivi” (decembrie 2026, pasul d)

Un email de la Lucian către înscrișii care **nu sunt în niciun grup real**. Fiecare
primește linkul lui spre `apartamentual.ro/sondaj.html?j=<jeton>`: patru întrebări,
fără logare. Răspunsurile intră în `sondaj_raspunsuri` cu `sursa = 'email'`.

Scriptul rulează pe calculatorul tău, **nu atinge baza de date, platforma sau zona de
plăți**. Doar citește un CSV și trimite emailuri prin API-ul Resend.

- Lista + jetoanele: `db_schema/sondaj-inactivi/4-lot-pentru-email.sql`
- Scriptul: `trimite-emailuri-sondaj.js` (textul e în funcția `continut()`)
- Citirea răspunsurilor: `db_schema/sondaj-inactivi/2-citeste-raspunsurile.sql`

---

## Cine primește

| | primește? |
|---|---|
| cont viu, fără grup real, cont mai vechi de 30 de zile | **da** |
| profil neterminat | **da** (marcat „profil neterminat” în listă) |
| a închis de două ori caseta de pe site | **da** (marcat; scoate-l cu `--fara` dacă nu vrei) |
| membru activ / cerere în așteptare / fondator, într-un grup real | nu |
| doar într-un exemplu sau într-un grup arhivat | da, aceeași regulă ca pe site |
| a terminat deja sondajul (pe site sau din email) | nu |
| ai casei, dezabonați, cei din `emailuri_stop` | nu |

## Pasul 0: lista, în ziua trimiterii

Supabase → SQL Editor → rulează **întreg** `4-lot-pentru-email.sql` → Download CSV →
de exemplu `C:\Users\lucia\Desktop\sondaj.csv`. Fiecare rând trebuie să aibă un `jeton`
de 32 de caractere.

## Pasul 1: proba (nu trimite nimic)

```powershell
cd C:\Users\lucia\proiecte\apartamentual
node scripts\emailuri-sondaj\trimite-emailuri-sondaj.js --csv="C:\Users\lucia\Desktop\sondaj.csv"
```

Deschide `scripts\emailuri-sondaj\local\previzualizare.html`. **Citește lista de adrese cu
ochiul** (filtrul nu prinde oamenii casei cu Gmail personal și nici adresele de mail
temporar). Ce scoți, scoți cu `--fara=a@b.ro,c@d.ro` pe **toate** rulările.

⚠️ În probă și în test, butonul NU are jetonul omului (altfel un clic al tău ar răspunde
în numele lui și i-ar închide sondajul). Are un jeton fals, iar pagina spune „Linkul acesta
nu funcționează”. Ca să încerci pagina pe bune, adaugă jetonul tău de probă:
`--jeton-test=<cele 32 de caractere>` (din „link proba”, `3-pagina-din-email.sql`).

## Pasul 2: test doar către tine

```powershell
$env:RESEND_API_KEY="re_..."
node scripts\emailuri-sondaj\trimite-emailuri-sondaj.js --csv="C:\Users\lucia\Desktop\sondaj.csv" --mod=test
```

Până la 2 emailuri către `apartamentual@ltfbstudio.ro`, cu `[TEST]` în subiect. Verifică
pe telefon diacriticele, butonul și expeditorul („Lucian Luță de la ApartamenTUal”).

## Pasul 3: lotul întreg

```powershell
node scripts\emailuri-sondaj\trimite-emailuri-sondaj.js --csv="C:\Users\lucia\Desktop\sondaj.csv" --mod=live --confirm-trimit
```

La final: `$env:RESEND_API_KEY=""` sau închide fereastra.

---

## După trimitere

- Răspunsurile la sondaj: `2-citeste-raspunsurile.sql`. Câți au **deschis** linkul (chiar
  fără să răspundă): `select count(*) from sondaj_jetoane where deschis_la is not null;`
- Cine răspunde direct la email ajunge pe `apartamentual@ltfbstudio.ro` (`REPLY_TO`).
- Cine răspunde „stop” se trece în tabela `emailuri_stop` (o prinde și lista de data
  viitoare) și în `EXCLUSI_IMPLICIT`.
- Jurnalele `local\trimise-*.json` împiedică trimiterea dublă. Nu le șterge. Conțin adrese
  reale; sunt acoperite de `scripts/*/local/` în `.gitignore`.
