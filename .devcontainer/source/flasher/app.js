// Page « Téléverser » : relie le DOM à DAP.js (global DAPjs, vendor/dap.umd.js).
import { TamponLignes } from './console.js';
import {
  decisionMiseAJour,
  estSteami,
  etatEncartApresDeconnexion,
  URL_REGLES_UDEV,
  TEXTE_ACCES_REFUSE,
  choisirCarteAutorisee,
  etatWebUSB,
  lireFirmwareEpingle,
  lireVersionSteami,
  messageErreur,
  messageRedemarrage,
  resumeProgramme,
  texteEncart,
  texteMiseAJour,
} from './support.js';
import { resynchroniser } from './resynchro.js';
import { lireSerie } from './serie.js';

const $ = (id) => document.getElementById(id);
const VENDOR_ID_DAPLINK = 0x0d28;
const BAUDS = 115200;

const tampon = new TamponLignes();
let dap = null;
let peripherique = null; // USBDevice de la connexion courante
let boucle = null; // lecture série en cours (lireSerie), null si arrêtée
let programme = null; // contenu de /firmware.json, ou null
let occupe = false;
let usbPossible = true; // false quand WebUSB est indisponible (encart affiché)
let lienTelechargement = null; // lien firmware.bin de l'encart, masqué sans programme
let rendu = false; // un rafraîchissement de la console est déjà planifié
let epingle = null; // firmware DAPLink embarqué (/daplink/firmware.json), ou null
let etatMaj = 'masque'; // encart de mise à jour : 'masque' | 'propose' | 'etapes'
let majReportee = false; // « Plus tard » cliqué : plus d'encart jusqu'au rechargement

function afficherMaj() {
  $('maj-daplink').hidden = etatMaj === 'masque';
  $('maj-ouvrir').hidden = etatMaj === 'etapes';
  $('maj-etapes').hidden = etatMaj !== 'etapes';
  $('maj-aide').hidden = etatMaj !== 'etapes';
}

async function chargerEpingle() {
  try {
    const rep = await fetch('/daplink/firmware.json', { cache: 'no-store' });
    epingle = rep.ok ? lireFirmwareEpingle(await rep.json()) : null;
  } catch {
    epingle = null;
  }
}

// Une mise à jour en cours (« etapes ») garde ses étapes ; seule une proposition se retire.
function masquerSiPropose() {
  if (etatMaj === 'propose') {
    etatMaj = 'masque';
    afficherMaj();
  }
}

// Interroge la carte (commande vendeur 0x9F). Toute erreur : pas d'encart.
// Appelée avant demarrerSerie() : aucun échange DAP concurrent.
async function verifierDaplink(device, connexion) {
  await epingleChargee;
  if (!epingle) return;
  if (!estSteami(device.serialNumber)) {
    masquerSiPropose();
    return;
  }
  try {
    const version = lireVersionSteami(await connexion.send(0x9f));
    const decision = decisionMiseAJour(version, epingle);
    if (decision === 'dev') {
      masquerSiPropose();
      return;
    }
    if (decision === 'a-jour') {
      etatMaj = 'masque';
    } else if (decision === 'ancien' && !majReportee) {
      $('maj-texte').textContent = texteMiseAJour(epingle.release);
      if (etatMaj === 'masque') etatMaj = 'propose';
    }
    afficherMaj();
  } catch {
    // pas d'encart, la connexion continue normalement
  }
}

// Le message d'accès refusé s'accompagne d'un lien vers la page udev du wiki.
function afficher(texte) {
  $('message').textContent = texte;
  if (texte === TEXTE_ACCES_REFUSE) {
    const lien = document.createElement('a');
    lien.href = URL_REGLES_UDEV;
    lien.target = '_blank';
    lien.rel = 'noopener';
    lien.textContent = 'Linux : accès à la carte';
    $('message').append(' ', lien);
  }
}

// Ferme une connexion, même à moitié ouverte : disconnect() de DAP.js ne ferme
// rien si connect() a échoué en route, d'où le close() de l'appareil, qui rend
// l'interface USB. La carte peut déjà être partie.
async function fermer(connexion, appareil) {
  await connexion?.disconnect().catch(() => {});
  await appareil?.close().catch(() => {});
}

// La seule STeaMi déjà autorisée, sinon null : la fenêtre de choix est alors
// ouverte. getDevices ne consomme pas l'activation du clic.
async function carteAutorisee() {
  try {
    return choisirCarteAutorisee(await navigator.usb.getDevices?.());
  } catch {
    return null;
  }
}

// Affiche le tampon (borné à 2000 lignes), au plus une fois par image.
function planifierConsole() {
  if (rendu) return;
  rendu = true;
  requestAnimationFrame(() => {
    rendu = false;
    const console_ = $('console');
    const colle = console_.scrollTop + console_.clientHeight >= console_.scrollHeight - 4;
    const lignes = tampon.lignes;
    console_.textContent = lignes.length ? lignes.join('\n') + '\n' : '';
    if (colle) console_.scrollTop = console_.scrollHeight;
  });
}

function majBoutons() {
  $('televerser').disabled = !dap || !programme || occupe;
  $('redemarrer').disabled = !dap || occupe;
  $('deconnecter').disabled = !dap || occupe;
  $('connecter').disabled = occupe || !!dap || !usbPossible;
}

function etatNonConnectee() {
  void boucle?.arreter();
  dap = null;
  peripherique = null;
  boucle = null;
  $('etat').textContent = 'Carte non connectée';
  $('progression').value = 0;
  majBoutons();
}

function demarrerSerie() {
  boucle = lireSerie(dap, { recevoir, surErreur: perdre });
}

function recevoir(texte) {
  tampon.ajouter(texte);
  planifierConsole();
}

// La lecture série a échoué sans que la page l'ait arrêtée. La carte est
// peut-être encore branchée : rendre l'interface USB, sinon la carte reste
// prise par cet onglet. close() seul : après un transfert en échec, la réponse
// qu'attend disconnect() de DAP.js peut ne jamais arriver. Boutons bloqués
// jusque-là : ce close() ne doit pas fermer une nouvelle connexion.
async function perdre(err) {
  occupe = true;
  majBoutons();
  afficher(messageErreur(err));
  await fermer(null, peripherique);
  etatNonConnectee();
  occupe = false;
  majBoutons();
}

async function arreterSerie() {
  if (!boucle) return;
  await boucle.arreter();
  boucle = null;
}

async function rafraichirBandeau() {
  try {
    const rep = await fetch('/firmware.json', { cache: 'no-store' });
    programme = rep.ok ? await rep.json() : null;
  } catch {
    programme = null;
  }
  $('bandeau').textContent = resumeProgramme(programme);
  if (lienTelechargement) lienTelechargement.hidden = !programme;
  majBoutons();
}

async function connecter() {
  if (dap || occupe) return; // déjà connectée : une seule boucle série à la fois
  occupe = true;
  majBoutons();
  let device = null;
  let nouvelle = null;
  try {
    device =
      (await carteAutorisee()) ??
      (await navigator.usb.requestDevice({ filters: [{ vendorId: VENDOR_ID_DAPLINK }] }));
    // Un onglet fermé en pleine lecture série laisse une réponse dans la file
    // du DAPLink : la connexion échouerait sur « Bad response ».
    await resynchroniser(new DAPjs.WebUSB(device));
    nouvelle = new DAPjs.DAPLink(new DAPjs.WebUSB(device));
    nouvelle.on(DAPjs.DAPLink.EVENT_PROGRESS, (p) => {
      $('progression').value = p;
    });
    await nouvelle.connect();
    await nouvelle.setSerialBaudrate(BAUDS);
    await verifierDaplink(device, nouvelle);
    dap = nouvelle;
    peripherique = device;
    $('etat').textContent = 'Carte connectée';
    afficher('');
    demarrerSerie();
  } catch (err) {
    // Connexion à moitié ouverte : la refermer, sinon l'interface reste prise
    // et l'essai suivant croirait la carte utilisée par un autre onglet.
    await fermer(nouvelle, device);
    afficher(messageErreur(err));
    etatNonConnectee();
  } finally {
    occupe = false;
    majBoutons();
  }
}

// Rend la carte (lecture série arrêtée, interface USB fermée) : un autre
// onglet ou programme peut s'en servir.
async function deconnecter() {
  if (!dap || occupe) return;
  occupe = true;
  majBoutons();
  try {
    await arreterSerie();
    await fermer(dap, peripherique);
    etatNonConnectee();
    afficher("Carte déconnectée : un autre onglet ou programme peut maintenant s'en servir.");
  } finally {
    occupe = false;
    majBoutons();
  }
}

async function televerser() {
  occupe = true;
  majBoutons();
  try {
    await arreterSerie();
    $('progression').value = 0;
    afficher('Téléversement en cours…');
    const rep = await fetch('/firmware.bin', { cache: 'no-store' });
    if (!rep.ok) throw new Error('Programme introuvable : lancez steami-compiler.');
    const donnees = await rep.arrayBuffer();
    if (programme && donnees.byteLength !== programme.taille) {
      await rafraichirBandeau();
      afficher('Le programme vient de changer : cliquez à nouveau sur Téléverser.');
      return;
    }
    await dap.flash(donnees);
    // Pas de dap.reset() ici : le DAPLink redémarre déjà la carte à la fin du
    // flash (auto_rst). Depuis steamicc/DAPLink#10, reset() redémarre vraiment
    // la carte : l'appeler ici ferait démarrer le programme deux fois.
    afficher('Programme téléversé.');
  } catch (err) {
    afficher(messageErreur(err));
  } finally {
    // Relance la lecture série si la carte est toujours là.
    if (dap && !boucle) demarrerSerie();
    occupe = false;
    majBoutons();
  }
}

// Relance le programme sans débrancher la carte (DAP_ResetTarget). La lecture
// série est arrêtée pendant la commande : DAP.js n'ordonne pas les échanges
// de la boucle série et ceux de reset().
async function redemarrer() {
  occupe = true;
  majBoutons();
  try {
    await arreterSerie();
    afficher(messageRedemarrage(await dap.reset()));
  } catch (err) {
    afficher(messageErreur(err));
  } finally {
    if (dap && !boucle) demarrerSerie();
    occupe = false;
    majBoutons();
  }
}

function afficherEncart() {
  const etat = etatWebUSB(navigator, window.top === window.self);
  if (etat === 'ok') return true;
  const encart = $('encart');
  encart.hidden = false;
  encart.textContent = texteEncart(etat) + ' ';
  const lien = document.createElement('a');
  lien.href = '/firmware.bin';
  lien.download = 'firmware.bin';
  lien.textContent = 'Télécharger firmware.bin';
  lien.hidden = !programme; // affiché seulement quand un programme existe
  lienTelechargement = lien;
  encart.append(lien);
  usbPossible = false;
  majBoutons();
  return false;
}

$('connecter').addEventListener('click', connecter);
$('deconnecter').addEventListener('click', deconnecter);
$('televerser').addEventListener('click', televerser);
$('redemarrer').addEventListener('click', redemarrer);
$('effacer').addEventListener('click', () => {
  tampon.vider();
  planifierConsole();
});

$('maj-ouvrir').addEventListener('click', () => {
  etatMaj = 'etapes';
  afficherMaj();
});
$('maj-plus-tard').addEventListener('click', () => {
  majReportee = true;
  etatMaj = 'masque';
  afficherMaj();
});

if (afficherEncart()) {
  navigator.usb.addEventListener('disconnect', (evenement) => {
    etatMaj = etatEncartApresDeconnexion(etatMaj);
    // Une autre carte autorisée (une micro:bit, une seconde STeaMi) peut partir.
    if (!dap || evenement.device !== peripherique) return;
    afficher('La carte a été débranchée.');
    etatNonConnectee();
  });
}

// Onglet fermé ou rechargé : libérer la carte sans attendre (au mieux ; la
// resynchronisation de la connexion suivante couvre le reste).
window.addEventListener('pagehide', () => {
  void boucle?.arreter();
  peripherique?.close().catch(() => {});
});

const epingleChargee = chargerEpingle();
rafraichirBandeau();
setInterval(rafraichirBandeau, 3000);
