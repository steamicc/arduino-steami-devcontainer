// Page « Téléverser » : relie le DOM à la connexion du paquet commun
// @steamicc/board-connection, que le wiki et l'éditeur utilisent aussi. Tout ce
// qui parle à la carte s'y corrige.
import './dapjs.js';
import './style.css';
import { carte } from '@steamicc/board-connection/carte';
import { ErreurLecteur, etatWebUSB } from '@steamicc/board-connection/carte-logique';
import { estSteami } from '@steamicc/board-connection/daplink';
import {
  decisionMiseAJour,
  lireFirmwareEpingle,
  lireVersionSteami,
} from '@steamicc/board-connection/micropython-logique';
import { TamponLignes } from './console.js';
import { brancherJacdac } from './jacdac.jsx';
import {
  URL_REGLES_UDEV,
  messageRedemarrage,
  phraseErreur,
  resumeProgramme,
  texteEncart,
  texteMiseAJour,
} from './support.js';
import { VueConsole } from './vue-console.js';

const $ = (id) => document.getElementById(id);
// Le nom de cette page pour le paquet, qui peut servir plusieurs composants.
const ID = 'televerser';

const tampon = new TamponLignes();
const vueConsole = new VueConsole($('console'), tampon);
let decodeur = new TextDecoder();
let etat = carte.etat;
let commande = false; // redémarrage ou déconnexion en cours
let programme = null; // contenu de /firmware.json, ou null
let usbPossible = true; // false quand WebUSB est indisponible (encart affiché)
let lienTelechargement = null; // lien firmware.bin de l'encart, masqué sans programme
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

// Une mise à jour en cours (« etapes ») garde ses étapes ; seule une proposition
// se retire. Débrancher la carte, une de ces étapes, ne change rien à l'encart.
function masquerSiPropose() {
  if (etatMaj === 'propose') {
    etatMaj = 'masque';
    afficherMaj();
  }
}

async function verifierDaplink() {
  await epingleChargee;
  if (!epingle) return;
  if (!estSteami(carte.numeroSerie)) {
    masquerSiPropose();
    return;
  }
  const reponse = await carte.lireReponseVersionDaplink();
  if (!reponse) return; // pas lue : ce n'est pas un DAPLink ancien
  const decision = decisionMiseAJour(lireVersionSteami(reponse), epingle);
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
}

function afficher(texte) {
  $('message').className = '';
  $('message').textContent = texte;
}

// L'accès refusé s'accompagne d'un lien vers la page udev du wiki.
function afficherErreur(erreur) {
  afficher(phraseErreur(erreur));
  $('message').className = 'erreur';
  if (erreur.raison !== 'acces-refuse') return;
  const lien = document.createElement('a');
  lien.href = URL_REGLES_UDEV;
  lien.target = '_blank';
  lien.rel = 'noopener';
  lien.textContent = 'Linux : accès à la carte';
  $('message').append(' ', lien);
}

function majBoutons() {
  const { connectee } = etat;
  const occupe = etat.occupee || commande;
  $('televerser').disabled = !connectee || !programme || occupe;
  $('redemarrer').disabled = !connectee || occupe;
  $('deconnecter').disabled = !connectee || occupe;
  $('connecter').disabled = occupe || connectee || !usbPossible;
}

// Le paquet annonce chaque changement, jusqu'à une fois par image quand la
// console défile : n'écrire dans la page que ce qui change.
function suivre(nouveau) {
  const avant = etat;
  etat = nouveau;
  if (etat.connectee !== avant.connectee) {
    $('etat').textContent = etat.connectee ? 'Carte connectée' : 'Carte non connectée';
    $('etat').className = etat.connectee ? 'connectee' : '';
    if (etat.connectee) {
      decodeur = new TextDecoder();
      afficher('');
    } else {
      $('progression').value = 0;
    }
  }
  if (etat.progression !== null && etat.progression !== avant.progression) {
    $('progression').value = etat.progression;
  }
  if (etat.erreur && etat.erreur !== avant.erreur) {
    afficherErreur({ message: etat.erreur, raison: etat.raison, dit: etat.erreurDite });
  }
  if (etat.connectee !== avant.connectee || etat.occupee !== avant.occupee) majBoutons();
}

function recevoir(octets) {
  tampon.ajouter(decodeur.decode(octets, { stream: true }));
  vueConsole.planifier();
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
  await carte.connecter(ID);
  if (carte.etat.connectee) await verifierDaplink();
}

// Une commande de la page que le paquet ne compte pas comme une occupation :
// les boutons l'attendent.
async function executer(fn) {
  commande = true;
  majBoutons();
  try {
    await fn();
  } finally {
    commande = false;
    majBoutons();
  }
}

// Rend la carte : un autre onglet ou programme peut s'en servir.
const deconnecter = () =>
  executer(async () => {
    await carte.deconnecter();
    afficher("Carte déconnectée : un autre onglet ou programme peut maintenant s'en servir.");
  });

// Relance le programme sans débrancher la carte.
const redemarrer = () =>
  executer(async () => {
    try {
      afficher(messageRedemarrage(await carte.redemarrer()));
    } catch (err) {
      afficherErreur(err);
    }
  });

// Le programme compilé, tel que le bandeau l'annonce.
async function lireProgramme() {
  let donnees;
  try {
    const rep = await fetch('/firmware.bin', { cache: 'no-store' });
    donnees = rep.ok ? await rep.arrayBuffer() : null;
  } catch {
    throw new ErreurLecteur('Le serveur de la page ne répond pas : lancez steami-televerser, puis réessayez.');
  }
  if (!donnees) throw new ErreurLecteur('Programme introuvable : lancez steami-compiler.');
  if (programme && donnees.byteLength !== programme.taille) {
    await rafraichirBandeau();
    throw new ErreurLecteur('Le programme vient de changer : cliquez à nouveau sur Téléverser.');
  }
  return donnees;
}

async function televerser() {
  $('progression').value = 0;
  afficher('Téléversement en cours…');
  await carte.televerser(ID, lireProgramme);
  if (carte.etat.connectee && !carte.etat.erreur) afficher('Programme téléversé.');
}

function afficherEncart() {
  const possible = etatWebUSB(navigator, window.top === window.self);
  if (possible === 'ok') return;
  const encart = $('encart');
  encart.hidden = false;
  encart.textContent = texteEncart(possible) + ' ';
  const lien = document.createElement('a');
  lien.href = '/firmware.bin';
  lien.download = 'firmware.bin';
  lien.textContent = 'Télécharger firmware.bin';
  lien.hidden = !programme; // affiché seulement quand un programme existe
  lienTelechargement = lien;
  encart.append(lien);
  usbPossible = false;
  majBoutons();
}

$('connecter').addEventListener('click', connecter);
$('deconnecter').addEventListener('click', deconnecter);
$('televerser').addEventListener('click', televerser);
$('redemarrer').addEventListener('click', redemarrer);
$('effacer').addEventListener('click', () => vueConsole.vider());

$('maj-ouvrir').addEventListener('click', () => {
  etatMaj = 'etapes';
  afficherMaj();
});
$('maj-plus-tard').addEventListener('click', () => {
  majReportee = true;
  etatMaj = 'masque';
  afficherMaj();
});

brancherJacdac($('jacdac'), $('jacdac-modules'));
afficherEncart();
carte.abonner(suivre);
carte.ecouterSerie(recevoir);

// Onglet fermé ou rechargé : libérer la carte, au mieux. Le paquet
// resynchronise de toute façon le DAPLink à la connexion suivante.
window.addEventListener('pagehide', () => void carte.deconnecter());

const epingleChargee = chargerEpingle();
rafraichirBandeau();
setInterval(rafraichirBandeau, 3000);
