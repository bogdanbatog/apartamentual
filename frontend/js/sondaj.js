// ═══════════════════════════════════════════════════════════════════════
//  sondaj.js — caseta „Lucian și Liviu au o întrebare scurtă pentru tine”
//
//  Pasul (b) din NOTES (sondajul „de ce sunt inactivi oamenii”, 15-16 dec.).
//  Macheta aprobată: `_macheta-sondaj.html`. Tabela: `sondaj_raspunsuri`
//  (vezi db_schema/sondaj-inactivi/1-tabela-raspunsuri.sql).
//
//  CINE O VEDE
//   · nelogat  → pe orice pagină publică, după 30 s pe pagină SAU imediat
//                (3 s) de la a doua pagină deschisă în aceeași vizită.
//                1 întrebare cu variante + 1 text opțional.
//   · inactiv  → logat, fără niciun grup (nici activ, nici cerere în
//                așteptare), DOAR pe pagina principală. 4 pași.
//   · membru în grup, admin, cont de agenție → nimic.
//
//  CINE O PORNEȘTE
//   `nav.js`, la finalul lui `checkAuthState()`, după verificarea de
//   suspendare și de profil obligatoriu. Cine e redirecționat spre profil
//   nu ajunge aici (`nav.js` iese înainte). Contextul vine în
//   `window.__atuSondaj = { logat, userId, eAdmin, eAgentie }`.
//
//  „VĂZUT” = O SINGURĂ DATĂ
//   · nelogat: `localStorage['atu_sondaj_vazut'] = '1'`
//   · logat:   un rând în tabelă (verificat cu `rpc('sondaj_raspuns_dat')`),
//              plus `localStorage['atu_sondaj_vazut_<uid>']` ca să nu mai
//              chemăm baza la fiecare încărcare.
//   × pe drum, după cel puțin un răspuns, lasă un rând (`stare = 'inchis'`)
//   cu ce apucase să aleagă. × fără niciun răspuns: prima dată „mai
//   târziu” (revine după 3 zile, fără rând în bază), a doua oară rândul.
//
//  ⚠️ Insertul e FĂRĂ `.select()`: tabela nu are drept de SELECT, cererea
//     ar crăpa. Eroarea 23505 (al doilea rând pe același cont) = „deja văzut”.
//  ⚠️ FAIL CLOSED: dacă vreo verificare pică, caseta NU apare. Mai bine
//     pierdem un răspuns decât să-l întrebăm de două ori pe un membru.
//  ⚠️ Fără liniuță „—” în textele afișate (regula din CLAUDE.md).
// ═══════════════════════════════════════════════════════════════════════
(function () {
    'use strict';

    if (window.__atuSondajPornit) return;
    window.__atuSondajPornit = true;

    var ctx = window.__atuSondaj || {};
    if (typeof sb === 'undefined' || !sb) return;

    // ── Modul „din email” (pasul c, 17 dec.) ────────────────────────────
    // Pe `sondaj.html?j=<jeton>` pagina pune înainte
    // `window.__atuSondajEmail = { jeton, container, mesaj }`. Atunci:
    // fără logare, fără ×, întrebările de la „inactiv”, desenate în pagină
    // (nu colț de ecran), salvate prin `rpc('sondaj_email_salveaza')` după
    // FIECARE pas. `mesaj(tip)` e chemat de pagină pentru 'deja',
    // 'invalid', 'eroare'. Vezi db_schema/sondaj-inactivi/3-pagina-din-email.sql.
    var EMAIL = window.__atuSondajEmail || null;

    // Pagini unde caseta ar încurca: fluxuri de cont, plată, legal, admin,
    // machete locale, pagina sondajului din email.
    var cale = window.location.pathname || '/';
    var PAGINI_EXCLUSE = [
        'admin', 'register', 'reset-parola', 'profile-edit', 'accept-invite',
        'comanda-analiza', 'consultanta', 'termeni', 'gdpr', 'politica-',
        'newsletter-confirmat', '/sondaj', '/_'
    ];
    if (!EMAIL && PAGINI_EXCLUSE.some(function (f) { return cale.indexOf(f) !== -1; })) return;

    var CHEIE_NELOGAT = 'atu_sondaj_vazut';
    function citesteLocal(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }
    function scrieLocal(k, v) { try { localStorage.setItem(k, v); } catch (e) {} }

    // ── „Mai târziu” (decis de Lucian, 16 dec.) ─────────────────────────
    // Primul ×, fără niciun răspuns ales = „mai târziu”: NU se scrie rând
    // în bază, doar data în browser; caseta revine după 3 zile. Al doilea ×
    // = „nu”, abia atunci rândul `stare = 'inchis'`. Rândul nu se poate
    // scrie de două ori (fără UPDATE, index unic pe cont), de aceea
    // amânarea stă doar în browser (deci e pe dispozitiv, nu pe cont).
    var ZILE_AMANARE = 3;
    var CHEIE_AMANAT = ctx.logat ? 'atu_sondaj_amanat_' + ctx.userId : 'atu_sondaj_amanat';
    var amanatLa = parseInt(citesteLocal(CHEIE_AMANAT) || '0', 10) || 0;
    if (!EMAIL && amanatLa && Date.now() - amanatLa < ZILE_AMANARE * 86400000) return;

    // ── Cine e și dacă îl întrebăm ──────────────────────────────────────
    if (EMAIL) {
        pornesteEmail();
    } else if (ctx.logat) {
        pornesteInactiv();
    } else {
        pornesteNelogat();
    }

    function pornesteNelogat() {
        if (citesteLocal(CHEIE_NELOGAT) === '1') return;
        var n = 0;
        try {
            n = parseInt(sessionStorage.getItem('atu_sondaj_pagini') || '0', 10) + 1;
            sessionStorage.setItem('atu_sondaj_pagini', String(n));
        } catch (e) { n = 1; }
        setTimeout(function () {
            // între timp poate s-a logat sau a închis-o în alt tab
            if (citesteLocal(CHEIE_NELOGAT) === '1') return;
            arata('nelogat');
        }, n >= 2 ? 3000 : 30000);
    }

    function pornesteInactiv() {
        if (!ctx.userId || ctx.eAdmin || ctx.eAgentie) return;
        if (cale !== '/' && cale !== '/index.html') return;
        var cheie = 'atu_sondaj_vazut_' + ctx.userId;
        if (citesteLocal(cheie) === '1') return;

        // „În grup” = membru activ SAU cerere în așteptare, dar NUMAI într-un
        // grup real și nearhivat. Exemplele (`is_demo`) și grupurile arhivate
        // nu contează: Lucian avea o cerere veche, din iulie, la un exemplu
        // arhivat între timp, și caseta îl socotea greșit „în grup” (16 dec.).
        Promise.all([
            sb.rpc('sondaj_raspuns_dat'),
            sb.from('grup_membri').select('grup_id')
              .eq('user_id', ctx.userId).in('status', ['activ', 'pending'])
        ]).then(function (r) {
            var dat = r[0], membru = r[1];
            if (!dat || dat.error || dat.data !== false) {
                if (dat && dat.data === true) scrieLocal(cheie, '1');
                return null;
            }
            if (!membru || membru.error) return null;
            var ids = (membru.data || []).map(function (m) { return m.grup_id; });
            if (!ids.length) return true;   // niciun grup
            return sb.from('grupuri').select('id, status, is_demo').in('id', ids).then(function (g) {
                if (!g || g.error) return null;
                var reale = (g.data || []).filter(function (x) {
                    return x.is_demo !== true && x.status !== 'arhivat';
                });
                return reale.length === 0;
            });
        }).then(function (faraGrup) {
            if (faraGrup === true) setTimeout(function () { arata('inactiv'); }, 2000);
        }).catch(function (e) { console.warn('Sondaj: verificarea a eșuat, nu arătăm caseta:', e); });
    }

    // Din email: doar jetonul decide. 'deschis' = întrebările; altfel pagina
    // arată mesajul ei ('deja', 'invalid', 'eroare').
    function pornesteEmail() {
        if (!EMAIL.jeton) { EMAIL.mesaj('invalid'); return; }
        sb.rpc('sondaj_email_stare', { p_jeton: EMAIL.jeton }).then(function (r) {
            if (!r || r.error) { EMAIL.mesaj('eroare'); return; }
            if (r.data === 'deschis') arata('inactiv');
            else EMAIL.mesaj(r.data === 'deja' ? 'deja' : 'invalid');
        }).catch(function () { EMAIL.mesaj('eroare'); });
    }

    // ── Conținutul (din macheta aprobată) ───────────────────────────────
    var SALUT = {
        nelogat: '<b>Salut, suntem Lucian și Liviu,</b> arhitecții din spatele ApartamenTUal.',
        inactiv: '<b>Salut, suntem Lucian și Liviu,</b> arhitecții din spatele ApartamenTUal.<span class="s-lung"> Ți-ai făcut cont la noi și vrem să înțelegem ce ai căutat aici și ce ți-a lipsit.</span>'
    };

    var PASI = {
        nelogat: [
            { tip: 'unul', camp: 'motiv', q: 'Ne-ar ajuta mult să știm: ce te-a făcut curios să intri aici?', opt: [
                'Vreau să înțeleg cum funcționează construcția în grup',
                'Mă gândesc să-mi iau un apartament și caut alternative',
                'Caut un grup sau un teren în zona mea',
                'Am auzit de voi și am vrut să văd despre ce e vorba',
                'Altceva'] },
            { tip: 'text', q: 'Mulțumim! E ceva ce nu ți-a fost clar până acum?', sub: 'Opțional. Orice, cât de mic.', btn: 'Trimite', sari: 'Nu, e în regulă' }
        ],
        inactiv: [
            { tip: 'unul', camp: 'motiv', q: 'Ce te-a adus pe ApartamenTUal?', opt: [
                'Caut un apartament pentru mine sau familia mea, în următorii 1-2 ani',
                'Mă interesează ideea, dar nu sunt încă pregătit',
                'Am un teren sau știu un teren',
                'Lucrez în domeniu (arhitect, constructor etc.)',
                'Am auzit de voi și am fost curios',
                'Altceva'] },
            { tip: 'doua', camp: 'piedici', q: 'Ce te-a oprit până acum să intri într-un grup?', sub: 'Poți alege cel mult două.', opt: [
                'Nu e momentul potrivit pentru mine (bani, timp)',
                'Nu am găsit un grup sau un teren în zona care mă interesează',
                'Nu înțeleg exact cum funcționează sau ce trebuie să fac',
                'Mi-e teamă de riscuri: juridice, financiare, oameni pe care nu-i cunosc',
                'Mă așteptam la altceva (de exemplu, apartamente gata de cumpărat)',
                'Vreau să văd întâi cum se termină Județului Housing',
                'Altceva'] },
            { tip: 'text', q: null, sub: 'Opțional, dar e partea care ne ajută cel mai mult.', btn: 'Mai departe', sari: 'Sar peste' },
            { tip: 'telefon', q: 'Ai vrea să vorbim 15 minute la telefon?', sub: 'Doar ca să te ascultăm. Nu vindem nimic.' }
        ]
    };

    // Întrebarea liberă la inactivi depinde de piedicile bifate.
    function intrebareText() {
        var p = stare.piedici;
        if (p.some(function (x) { return x.indexOf('Nu înțeleg') === 0; })) return 'Care e primul lucru care nu ți-a fost clar?';
        if (p.some(function (x) { return x.indexOf('Mă așteptam') === 0; })) return 'La ce te așteptai când ți-ai făcut cont?';
        return 'Ce ar trebui să se schimbe ca să faci următorul pas?';
    }

    // ── Starea casetei ──────────────────────────────────────────────────
    var PUBLIC, box;
    var stare = {
        pas: 0, deschis: false, salvat: false,
        motiv: null, piedici: [], intrebare_text: null, raspuns_text: null,
        vrea_telefon: null, telefon: '', telefonDa: false
    };

    function arata(publicul) {
        if (document.getElementById('sondaj')) return;
        PUBLIC = publicul;
        puneCss();
        box = document.createElement('div');
        box.id = 'sondaj';
        box.setAttribute('role', 'dialog');
        box.setAttribute('aria-label', 'Întrebare de la Lucian și Liviu');
        if (EMAIL) {
            box.className = 'in-pagina';
            box.removeAttribute('role');
            stare.deschis = true;
            EMAIL.container.appendChild(box);
        } else {
            document.body.appendChild(box);
        }
        deseneaza();
        window.addEventListener('resize', function () {
            if (box && box.isConnected) box.classList.toggle('strans', ePeTelefon() && !stare.deschis);
        });
    }

    function ePeTelefon() { return window.innerWidth <= 600; }

    // ── Salvarea: un singur insert, la final sau la × ────────────────────
    function salveaza(stareFinala) {
        if (stare.salvat) return;
        stare.salvat = true;

        // „văzut” se notează local oricum, chiar dacă insertul pică:
        // nu-l mai întrebăm a doua oară.
        if (PUBLIC === 'nelogat') scrieLocal(CHEIE_NELOGAT, '1');
        else scrieLocal('atu_sondaj_vazut_' + ctx.userId, '1');

        var rand = {
            tip_public: PUBLIC,
            stare: stareFinala,
            motiv: stare.motiv,
            raspuns_text: stare.raspuns_text ? stare.raspuns_text.slice(0, 3000) : null,
            intrebare_text: stare.raspuns_text ? (stare.intrebare_text || '').slice(0, 300) : null,
            pagina: cale.slice(0, 200)
        };
        if (PUBLIC === 'inactiv') {
            rand.piedici = stare.piedici.length ? stare.piedici.slice(0, 2) : null;
            rand.vrea_telefon = stare.vrea_telefon;
            rand.telefon = stare.vrea_telefon && stare.telefon ? stare.telefon.slice(0, 40) : null;
            // `user_id` nu se trimite: îl pune baza singură (default auth.uid()).
        }

        sb.from('sondaj_raspunsuri').insert(rand).then(function (res) {
            if (res && res.error && res.error.code !== '23505') {
                console.warn('Sondaj: răspunsul nu s-a salvat:', res.error);
            }
        }).catch(function (e) { console.warn('Sondaj: răspunsul nu s-a salvat:', e); });
    }

    // Din email: după fiecare pas, rândul întreg (tot ce s-a ales până
    // acum). Apelurile merg la coadă, unul după altul, ca 'terminat' să nu
    // fie întrecut de un 'inchis' rămas pe drum.
    var coadaEmail = Promise.resolve();
    function salveazaEmail(stareFinala) {
        if (stareFinala === 'inchis' && !aRaspunsCeva()) return;
        var areText = !!stare.raspuns_text;
        var args = {
            p_jeton: EMAIL.jeton,
            p_stare: stareFinala,
            p_motiv: stare.motiv,
            p_piedici: stare.piedici.length ? stare.piedici.slice(0, 2) : null,
            p_intrebare_text: areText ? (stare.intrebare_text || '').slice(0, 300) : null,
            p_raspuns_text: areText ? stare.raspuns_text.slice(0, 3000) : null,
            p_vrea_telefon: stare.vrea_telefon,
            p_telefon: stare.vrea_telefon && stare.telefon ? stare.telefon.slice(0, 40) : null
        };
        coadaEmail = coadaEmail.then(function () {
            return sb.rpc('sondaj_email_salveaza', args).then(function (r) {
                if (!r || r.error || r.data !== 'salvat') {
                    console.warn('Sondaj (email): răspunsul nu s-a salvat:', r && (r.error || r.data));
                }
            });
        }).catch(function (e) { console.warn('Sondaj (email): răspunsul nu s-a salvat:', e); });
    }

    function aRaspunsCeva() {
        return !!(stare.motiv || stare.piedici.length || stare.raspuns_text || stare.vrea_telefon !== null);
    }

    function inchide() {
        // × pe ecranul „Mulțumim!” nu mai salvează nimic (s-a salvat deja).
        // Prima dată, fără niciun răspuns: doar amânăm (vezi ZILE_AMANARE).
        if (!stare.salvat && !aRaspunsCeva() && !amanatLa) {
            scrieLocal(CHEIE_AMANAT, String(Date.now()));
            if (box) box.remove();
            box = null;
            return;
        }
        salveaza('inchis');
        if (box) box.remove();
        box = null;
    }

    function mergiMaiDeparte() {
        stare.pas++;
        var gata = stare.pas >= PASI[PUBLIC].length;
        if (EMAIL) salveazaEmail(gata ? 'terminat' : 'inchis');
        else if (gata) salveaza('terminat');
        deseneaza();
        if (EMAIL && box) box.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
    }

    // ── Desenul ─────────────────────────────────────────────────────────
    var POZE = '<img src="/assets/images/echipa/lucian-luta.jpg" alt="Lucian">'
             + '<img src="/assets/images/echipa/liviu-fabian.jpg" alt="Liviu">';

    function deseneaza() {
        if (!box) return;
        var pasi = PASI[PUBLIC], n = pasi.length, p = pasi[stare.pas];
        box.classList.toggle('strans', ePeTelefon() && !stare.deschis);

        var h = '<div class="s-bara"><div class="s-poze">' + POZE + '</div>'
              + '<p><b>Lucian și Liviu</b> au o întrebare scurtă pentru tine.</p>'
              + '<button type="button" class="s-btn" data-a="deschide">Răspund</button></div>'
              + (EMAIL ? '' : '<button type="button" class="s-x" title="Închide" aria-label="Închide">×</button>')
              + '<div class="s-cap"><div class="s-poze">' + POZE + '</div>'
              + '<p class="s-salut">' + SALUT[PUBLIC] + '</p></div>';

        if (!p) {
            h += '<p class="s-gata"><b>Mulțumim!</b> Citim fiecare răspuns, chiar noi doi.</p>'
               + (EMAIL
                  ? '<div class="s-jos"><span></span><a class="s-btn" href="/">Mergi pe site</a></div>'
                  : '<div class="s-jos"><span></span><button type="button" class="s-btn" data-a="inchide">Închide</button></div>');
            box.innerHTML = h; lega(); return;
        }

        var q = p.q || intrebareText();
        h += '<p class="s-q">' + q + '</p>' + (p.sub ? '<p class="s-sub">' + p.sub + '</p>' : '');

        if (p.tip === 'unul' || p.tip === 'doua') {
            var alese = p.tip === 'unul' ? (stare.motiv ? [stare.motiv] : []) : stare.piedici;
            p.opt.forEach(function (o, i) {
                h += '<button type="button" class="s-opt' + (alese.indexOf(o) >= 0 ? ' ales' : '') + '" data-o="' + i + '">' + o + '</button>';
            });
        }
        if (p.tip === 'text') {
            h += '<textarea maxlength="3000" placeholder="Scrie aici, în cuvintele tale"></textarea>';
        }
        if (p.tip === 'telefon') {
            h += '<button type="button" class="s-opt' + (stare.telefonDa ? ' ales' : '') + '" data-tel="da">Da, sunați-mă</button>'
               + (stare.telefonDa ? '<input type="tel" maxlength="40" autocomplete="tel" placeholder="Numărul tău de telefon" style="margin:0 0 6px">' : '')
               + '<button type="button" class="s-opt" data-tel="nu">Nu, mulțumesc</button>';
        }

        var dreapta = '';
        if (p.tip === 'doua') dreapta = '<button type="button" class="s-btn" data-a="next"' + (stare.piedici.length ? '' : ' disabled') + '>Mai departe</button>';
        if (p.tip === 'text') dreapta = '<button type="button" class="s-btn" data-a="trimite-text">' + p.btn + '</button>';
        if (p.tip === 'telefon' && stare.telefonDa) dreapta = '<button type="button" class="s-btn" data-a="trimite-tel" disabled>Trimite</button>';

        h += '<div class="s-jos"><span><span class="s-pas">' + (stare.pas + 1) + ' din ' + n + '</span>'
           + ' &nbsp; <button type="button" class="s-link" data-a="sari">' + (p.sari || 'Sar peste') + '</button></span>' + dreapta + '</div>';
        box.innerHTML = h;
        lega();

        var tel = box.querySelector('input[type=tel]');
        if (tel) {
            tel.value = stare.telefon;
            var verifica = function () {
                stare.telefon = tel.value.trim();
                // cel puțin 6 cifre, ca să nu trimită „da” cu câmpul gol
                var cifre = stare.telefon.replace(/\D/g, '').length;
                box.querySelector('[data-a="trimite-tel"]').disabled = cifre < 6;
            };
            tel.addEventListener('input', verifica);
            verifica();
            tel.focus();
        }
    }

    function lega() {
        var x = box.querySelector('.s-x');
        if (x) x.onclick = function (e) { e.stopPropagation(); inchide(); };
        var bara = box.querySelector('.s-bara');
        if (bara) bara.onclick = function () { stare.deschis = true; deseneaza(); };

        var p = PASI[PUBLIC][stare.pas];

        box.querySelectorAll('[data-a]').forEach(function (b) {
            b.onclick = function (e) {
                e.stopPropagation();
                var a = b.getAttribute('data-a');
                if (a === 'deschide') { stare.deschis = true; deseneaza(); return; }
                if (a === 'inchide') { inchide(); return; }
                if (a === 'trimite-text') {
                    var t = (box.querySelector('textarea').value || '').trim();
                    stare.raspuns_text = t || null;
                    stare.intrebare_text = p.q || intrebareText();
                }
                if (a === 'sari' && p && p.tip === 'text') {
                    stare.raspuns_text = null; stare.intrebare_text = null;
                }
                if (a === 'sari' && p && p.tip === 'telefon') {
                    stare.vrea_telefon = null; stare.telefonDa = false;
                }
                if (a === 'trimite-tel') {
                    stare.vrea_telefon = true;
                }
                mergiMaiDeparte();
            };
        });

        box.querySelectorAll('[data-o]').forEach(function (b) {
            b.onclick = function () {
                var o = p.opt[parseInt(b.getAttribute('data-o'), 10)];
                if (p.tip === 'unul') {
                    stare.motiv = o;
                    b.classList.add('ales');
                    setTimeout(mergiMaiDeparte, 250);
                    return;
                }
                var i = stare.piedici.indexOf(o);
                if (i >= 0) stare.piedici.splice(i, 1);
                else { if (stare.piedici.length >= 2) stare.piedici.shift(); stare.piedici.push(o); }
                deseneaza();
            };
        });

        box.querySelectorAll('[data-tel]').forEach(function (b) {
            b.onclick = function () {
                if (b.getAttribute('data-tel') === 'nu') {
                    stare.vrea_telefon = false; stare.telefonDa = false; stare.telefon = '';
                    mergiMaiDeparte();
                    return;
                }
                stare.telefonDa = true;
                deseneaza();
            };
        });
    }

    // ── Stilul (identic cu macheta) ─────────────────────────────────────
    function puneCss() {
        if (document.getElementById('sondaj-css')) return;
        var st = document.createElement('style');
        st.id = 'sondaj-css';
        st.textContent = [
            '#sondaj{ position:fixed; right:24px; bottom:24px; width:380px; z-index:9000;',
            '  background:#faf8f3; color:#1a1a1a; border:1px solid rgba(0,0,0,0.12); border-radius:14px;',
            '  box-shadow:0 12px 40px rgba(0,0,0,0.18); font-family:"Mona Sans",-apple-system,"Segoe UI",Arial,sans-serif;',
            '  padding:18px 20px 14px; animation:sondajIn .35s ease; box-sizing:border-box; }',
            '@keyframes sondajIn{ from{ opacity:0; transform:translateY(16px);} to{ opacity:1; transform:none;} }',
            '#sondaj .s-bara{ display:none; }',
            '@media(max-width:600px){',
            '  #sondaj{ left:10px; right:10px; bottom:10px; width:auto; border-radius:14px;',
            '    max-height:58vh; overflow:auto; padding:12px 14px 10px; }',
            '  #sondaj .s-salut .s-lung{ display:none; }',
            '  #sondaj .s-poze img{ width:28px; height:28px; }',
            '  #sondaj .s-salut{ font-size:12px; }',
            '  #sondaj .s-q{ font-size:14px; margin:10px 0 2px; }',
            '  #sondaj .s-sub{ font-size:11px; margin:0 0 6px; }',
            '  #sondaj .s-opt{ font-size:13px; padding:7px 10px; margin:0 0 5px; }',
            '  #sondaj textarea{ min-height:56px; }',
            '  #sondaj .s-jos{ margin-top:6px; }',
            '  #sondaj.strans{ padding:10px 12px; cursor:pointer; }',
            '  #sondaj.strans > *:not(.s-bara):not(.s-x){ display:none; }',
            '  #sondaj.strans .s-bara{ display:flex; align-items:center; gap:10px; padding-right:22px; }',
            '  #sondaj.strans .s-x{ top:50%; transform:translateY(-50%); right:6px; }',
            '  #sondaj .s-bara p{ margin:0; font-size:13px; line-height:1.35; flex:1; }',
            '  #sondaj .s-bara .s-btn{ font-size:13px; padding:6px 12px; white-space:nowrap; }',
            '}',
            '#sondaj .s-cap{ display:flex; gap:12px; align-items:flex-start; padding-right:22px; }',
            '#sondaj .s-poze{ display:flex; flex-shrink:0; }',
            '#sondaj .s-poze img{ width:38px; height:38px; border-radius:50%; object-fit:cover; border:2px solid #faf8f3; }',
            '#sondaj .s-poze img + img{ margin-left:-12px; }',
            '#sondaj .s-salut{ font-size:13px; line-height:1.45; color:#555; margin:0; }',
            '#sondaj .s-salut b{ color:#1a1a1a; font-weight:600; }',
            '#sondaj .s-x{ position:absolute; top:10px; right:12px; border:0; background:none; font-size:20px;',
            '  line-height:1; color:#8a8a8a; cursor:pointer; padding:4px; }',
            '#sondaj .s-x:hover{ color:#1a1a1a; }',
            '#sondaj .s-q{ font-size:16px; font-weight:600; line-height:1.35; margin:14px 0 4px; }',
            '#sondaj .s-sub{ font-size:12px; color:#8a8a8a; margin:0 0 10px; }',
            '#sondaj .s-opt{ display:block; width:100%; text-align:left; font:inherit; font-size:14px; line-height:1.35;',
            '  padding:9px 12px; margin:0 0 6px; border:1px solid rgba(0,0,0,0.18); border-radius:8px;',
            '  background:#fff; color:#1a1a1a; cursor:pointer; transition:background .15s, border-color .15s; }',
            '#sondaj .s-opt:hover{ border-color:#1a1a1a; }',
            '#sondaj .s-opt.ales{ background:#1a1a1a; color:#fff; border-color:#1a1a1a; }',
            '#sondaj textarea, #sondaj input[type=tel]{ width:100%; box-sizing:border-box; font:inherit; font-size:14px;',
            '  padding:9px 12px; border:1px solid rgba(0,0,0,0.25); border-radius:8px; background:#fff; resize:vertical; }',
            '#sondaj textarea{ min-height:76px; }',
            '#sondaj .s-jos{ display:flex; justify-content:space-between; align-items:center; margin-top:10px; gap:10px; }',
            '#sondaj .s-pas{ font-size:11px; color:#8a8a8a; font-family:"JetBrains Mono",Consolas,monospace; }',
            '#sondaj .s-link{ border:0; background:none; font:inherit; font-size:13px; color:#8a8a8a; cursor:pointer;',
            '  text-decoration:underline; text-underline-offset:3px; padding:0; }',
            '#sondaj .s-btn{ font:inherit; font-size:14px; font-weight:500; padding:8px 16px; border-radius:100px;',
            '  border:1px solid #1a1a1a; background:#1a1a1a; color:#fff; cursor:pointer; }',
            '#sondaj .s-btn:disabled{ opacity:0.35; cursor:default; }',
            '#sondaj .s-gata{ font-size:15px; line-height:1.5; margin:14px 0 4px; }',
            // Din email: în pagină, nu în colțul ecranului (sondaj.html).
            '#sondaj.in-pagina{ position:relative; right:auto; bottom:auto; left:auto; width:auto; max-width:520px;',
            '  max-height:none; overflow:visible; margin:0 auto; padding:22px 24px 18px; }',
            '#sondaj.in-pagina .s-cap{ padding-right:0; }',
            '#sondaj.in-pagina .s-salut .s-lung{ display:inline; }',
            '#sondaj.in-pagina a.s-btn{ text-decoration:none; display:inline-block; }'
        ].join('\n');
        document.head.appendChild(st);
    }
})();
