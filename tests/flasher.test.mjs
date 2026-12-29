// Tests de la logique pure de la page « Téléverser » (console.js, support.js).
// Lancer : npm test, dans .devcontainer/source/flasher
import test from 'node:test';
import assert from 'node:assert/strict';

import { LONGUEUR_MAX, TamponLignes } from '../.devcontainer/source/flasher/src/console.js';
import {
  URL_REGLES_UDEV,
  messageRedemarrage,
  phraseErreur,
  resumeProgramme,
  texteEncart,
  texteMiseAJour,
} from '../.devcontainer/source/flasher/src/support.js';
import { messageFrancais, ditDe } from '../.devcontainer/source/flasher/node_modules/@steamicc/board-connection/src/carte-logique.mjs';
import { dire, texteDe } from '../.devcontainer/source/flasher/node_modules/@steamicc/board-connection/src/dits.mjs';

// Ce que la connexion du paquet peut dire (carte.mjs, carte-logique.mjs).
const CODES_CARTE = [
  'aucun-choix',
  'usb-interdit',
  'acces-refuse',
  'deja-utilisee',
  'sans-carte',
  'debranchee',
  'debranchee-usb',
  'transfert',
  'flash-en-cours',
  'dapjs-introuvable',
  'daplink-decale',
  'echec',
];

test('TamponLignes : ajouter ne renvoie que les lignes complètes', () => {
  const t = new TamponLignes();
  assert.deepEqual(t.ajouter('a\nb'), ['a']);
  assert.deepEqual(t.ajouter('c\n'), ['bc']);
  assert.deepEqual(t.lignes, ['a', 'bc']);
});

test('TamponLignes : retire les lignes les plus anciennes au-delà de 2000', () => {
  const t = new TamponLignes();
  for (let i = 0; i < 2005; i++) t.ajouter(`ligne ${i}\n`);
  assert.equal(t.lignes.length, 2000);
  assert.equal(t.lignes[0], 'ligne 5');
  assert.equal(t.lignes[1999], 'ligne 2004');
});

test('TamponLignes : vider remet le tampon à zéro', () => {
  const t = new TamponLignes();
  t.ajouter('a\nb');
  t.vider();
  assert.deepEqual(t.lignes, []);
  assert.deepEqual(t.ajouter('c\n'), ['c']);
});

test('TamponLignes : montre la ligne en cours', () => {
  const t = new TamponLignes();
  t.ajouter('21 ');
  t.ajouter('22 ');
  assert.deepEqual(t.lignes, ['21 22 ']);
  t.ajouter('fin\nsuite');
  assert.deepEqual(t.lignes, ['21 22 fin', 'suite']);
});

test('TamponLignes : coupe une ligne trop longue, sans rien perdre', () => {
  const t = new TamponLignes();
  const texte = 'mesure 21 ; '.repeat(1000);
  for (let i = 0; i < texte.length; i += 62) t.ajouter(texte.slice(i, i + 62));
  assert.ok(t.lignes.length > 1);
  assert.ok(t.lignes.every((ligne) => ligne.length <= LONGUEUR_MAX));
  assert.equal(t.lignes.join(''), texte);
});

// La phrase de la page pour une erreur de Chrome ou de DAP.js.
function phrase(name, message, etape = 'connexion') {
  const err = Object.assign(new Error(message), { name });
  return phraseErreur({ message: messageFrancais(err, etape), dit: ditDe(err, etape) });
}

test('phraseErreur : erreurs de Chrome, avec les mots de cette page', () => {
  assert.equal(phrase('NotFoundError', 'No device selected.'), 'Aucune carte choisie.');
  assert.match(phrase('NotFoundError', 'The device was disconnected.'), /débranchée/);
  assert.match(phrase('SecurityError', 'Access denied.'), /règle udev/);
  assert.match(
    phrase('SecurityError', 'Failed ... permissions policy ... usb'),
    /ouvrir la page dans un onglet/,
  );
  assert.match(
    phrase('NetworkError', 'Unable to claim interface.'),
    /cliquez sur « Déconnecter » dans l'autre onglet/,
  );
  assert.match(phrase('NetworkError', 'A transfer error has occurred.'), /rebranchez-la/);
  assert.equal(URL_REGLES_UDEV, 'https://wiki.steami.cc/docs/software/linux-udev');
});

test('phraseErreur : une autre erreur dit quoi faire, puis donne le texte d’origine', () => {
  const texte = phrase('Error', 'Bad response for 8 -> 17');
  assert.match(texte, /^La connexion à la carte a échoué : réessayez/);
  assert.match(texte, /débranchez la batterie et le câble/);
  assert.match(texte, /\(Bad response for 8 -> 17\)$/);
});

test('phraseErreur : aucune phrase ne parle des boutons du wiki', () => {
  for (const code of CODES_CARTE) {
    const dit = dire(code, { etape: 'console', brut: 'x' });
    const texte = phraseErreur({ message: texteDe(dit), dit });
    assert.doesNotMatch(texte, /Essayer sur la carte|\.bin|undefined/, code);
  }
});

test('phraseErreur : une erreur de la page reste telle quelle', () => {
  assert.equal(phraseErreur({ message: 'Programme introuvable.', dit: null }), 'Programme introuvable.');
});

test('messageRedemarrage : reset() réussi ou DAPLink trop ancien', () => {
  assert.match(messageRedemarrage(true), /Carte redémarrée/);
  const ancien = messageRedemarrage(false);
  assert.match(ancien, /DAPLink est trop ancien/);
  assert.match(ancien, /Débranchez-la puis rebranchez-la/);
});

test('resumeProgramme', () => {
  assert.equal(resumeProgramme(null), 'Aucun programme compilé : lancez steami-compiler');
  const r = resumeProgramme({ programme: 'src', date: '2026-11-24T10:00:00Z', taille: 20480 });
  assert.match(r, /src/);
  assert.match(r, /20 Ko/);
});

test('texteEncart : le plan B passe par firmware.bin, jamais par steami-copier', () => {
  for (const etat of ['iframe', 'absent']) {
    const texte = texteEncart(etat);
    assert.match(texte, /firmware\.bin/);
    assert.match(texte, /lecteur STEAMI/);
    assert.doesNotMatch(texte, /steami-copier/);
  }
  assert.match(texteEncart('iframe'), /Ports/);
  assert.match(texteEncart('iframe'), /steami-televerser/);
});

test('texteMiseAJour : mentionne la release', () => {
  assert.ok(texteMiseAJour('2026-11-26.37').includes('2026-11-26.37'));
});
