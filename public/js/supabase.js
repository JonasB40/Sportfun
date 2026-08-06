/**
 * supabase.js — Supabase client initialisatie
 *
 * Initialiseer de Supabase client met de project-URL en anonieme sleutel.
 * Vul SUPABASE_URL en SUPABASE_ANON_KEY in met de waarden van jouw Supabase project
 * (te vinden in het Supabase dashboard onder Project Settings > API).
 *
 * @module supabase
 */

import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm';

// ── Vervang deze waarden met jouw eigen Supabase projectgegevens ──
const SUPABASE_URL = 'https://coiocqvopxgvdezuwqou.supabase.co';
const SUPABASE_ANON_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNvaW9jcXZvcHhndmRlenV3cW91Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODAyMzU2OTcsImV4cCI6MjA5NTgxMTY5N30.q_c8US8ifQEeOITc7_5N8oGFHhl6Yf7YCcZSyByEHWg';

// Supabase project: coiocqvopxgvdezuwqou

/**
 * Opslag die tegen een leeggemaakte localStorage kan.
 *
 * HET PROBLEEM
 *   Sommige privacy- en cookie-opruimextensies wissen localStorage
 *   voortdurend leeg. Aanmelden lukt dan wel — supabase-js krijgt zijn
 *   tokens — maar zodra de app de sessie terugleest is die al gewist.
 *   Elk vervolgverzoek geldt dan als anoniem, waardoor de gebruiker zijn
 *   eigen profiel niet meer kan lezen en de app meldt dat het profiel
 *   ontbreekt. In een privévenster staan die extensies uit; dáár werkte
 *   het wel, en dat verschil bracht ons hier.
 *
 * DE OPLOSSING
 *   Een tussenlaag die alles óók in het geheugen houdt. Schrijven gaat
 *   naar allebei; lezen komt uit het geheugen zodra localStorage niets
 *   (meer) teruggeeft. Wist een extensie de opslag, dan blijft de sessie
 *   binnen het tabblad gewoon werken.
 *
 *   Het geheugen overleeft geen herlaadbeurt. Blijft localStorage
 *   onbetrouwbaar, dan moet de gebruiker na een herlaad opnieuw
 *   aanmelden — vervelend, maar oneindig beter dan helemaal niet binnen
 *   kunnen. Werkt localStorage normaal, dan verandert er niets.
 */
const geheugen = new Map();

const robuusteOpslag = {
  getItem(sleutel) {
    let waarde = null;
    try { waarde = window.localStorage.getItem(sleutel); } catch { /* geblokkeerd */ }
    if (waarde !== null) {
      // Houd het geheugen gelijk, zodat een latere wissing opgevangen wordt.
      geheugen.set(sleutel, waarde);
      return waarde;
    }
    return geheugen.has(sleutel) ? geheugen.get(sleutel) : null;
  },
  setItem(sleutel, waarde) {
    geheugen.set(sleutel, waarde);
    try { window.localStorage.setItem(sleutel, waarde); } catch { /* geblokkeerd */ }
  },
  removeItem(sleutel) {
    // Wel degelijk verwijderen: dit is de weg die uitloggen gebruikt.
    geheugen.delete(sleutel);
    try { window.localStorage.removeItem(sleutel); } catch { /* geblokkeerd */ }
  },
};

/**
 * De gedeelde Supabase client instantie.
 * Importeer deze in alle andere modules via:
 *   import { supabase } from './supabase.js?v=1786024573021';
 */
export const supabase = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
    storage: robuusteOpslag,
  },
});

/**
 * Lazy singleton voor de tijdelijke signup-client.
 * Slechts één extra GoTrueClient instantie — voorkomt de
 * "Multiple GoTrueClient instances" console-waarschuwing.
 *
 * De eigen storageKey ('sportfun-admin-signup') zorgt dat deze client
 * nooit botst met de hoofd-client (die de standaard sleutel gebruikt).
 */
let _signupClient = null;
function getSignupClient() {
  if (!_signupClient) {
    _signupClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
      auth: {
        persistSession: false,
        autoRefreshToken: false,
        storageKey: 'sportfun-admin-signup', // Eigen sleutel = geen conflict
      },
    });
  }
  return _signupClient;
}

/**
 * Maak een nieuw gebruikersaccount aan zonder de huidige sessie te verstoren.
 * Hergebruikt één vaste tijdelijke client (lazy singleton) zodat er nooit
 * meer dan twee GoTrueClient instanties tegelijk actief zijn.
 *
 * @param {string} email - E-mailadres van de nieuwe gebruiker.
 * @param {string} wachtwoord - Wachtwoord (min. 8 tekens).
 * @param {object} metadata - Extra gegevens: { voornaam, achternaam, rol }.
 * @returns {Promise<{gebruiker: object|null, fout: string|null}>}
 */
export async function maakGebruikerViaSignup(email, wachtwoord, metadata) {
  const { data, error } = await getSignupClient().auth.signUp({
    email,
    password: wachtwoord,
    options: { data: metadata },
  });

  if (error) {
    return { gebruiker: null, fout: error.message };
  }

  // Geeft de nieuwe gebruiker terug (met id) zonder de admin-sessie te raken
  return { gebruiker: data.user, fout: null };
}
