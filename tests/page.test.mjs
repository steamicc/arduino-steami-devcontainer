// Tests de la page « Téléverser » telle que l'image la sert (dist/app.js, avec
// le paquet commun et DAP.js), un faux document et une fausse carte WebUSB.
// Lancer : npm test, dans .devcontainer/source/flasher
import { after, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const OCTETS_PAR_LECTURE = 62;
const attendre = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// Attend une condition au lieu d'une durée : une machine chargée est lente.
async function jusqua(condition, quoi) {
  const limite = Date.now() + 5000;
  while (!condition()) {
    if (Date.now() > limite) assert.fail(`délai dépassé : ${quoi}`);
    await attendre(5);
  }
}

// Carte DAPLink vue par WebUSB : une réponse par commande, dans l'ordre.
function fausseCarte(serie) {
  const reponses = [];
  let lecteurs = []; // lectures USB en attente
  const endpoints = ['in', 'out'].map((direction, i) => ({
    direction,
    endpointNumber: i + 1,
    packetSize: 64,
    type: 'bulk',
  }));
  const carte = {
    vendorId: 0x0d28,
    productId: 0x0204,
    serialNumber: serie,
    opened: false,
    configuration: {
      interfaces: [
        {
          interfaceNumber: 0,
          alternates: [{ interfaceClass: 0xff, interfaceSubclass: 0, endpoints }],
        },
      ],
    },
    aEnvoyer: [], // octets écrits par le croquis, pas encore lus
    lectures: 0, // commandes de lecture série reçues
    enPanne: false,
    muette: false, // reçoit les commandes, n'y répond pas
    recus: [], // commandes reçues, sans les lectures série
    flash: [], // octets du programme écrits
    refus: 0, // ouvertures du flux d'écriture à refuser
    redemarre: true, // ce que le DAPLink répond à DAP_ResetTarget
    version: null, // octets de la réponse à 0x9F
    ecrire(texte) {
      carte.aEnvoyer.push(...new TextEncoder().encode(texte));
    },
    async open() {
      carte.opened = true;
    },
    // Annule les lectures en attente, comme le navigateur.
    async close() {
      carte.opened = false;
      const annulees = lecteurs;
      lecteurs = [];
      for (const { reject } of annulees) {
        reject(Object.assign(new Error('The transfer was cancelled.'), { name: 'AbortError' }));
      }
    },
    async selectConfiguration() {},
    async claimInterface() {},
    async transferOut(_numero, donnees) {
      if (carte.muette) return { status: 'ok', bytesWritten: 64 };
      const octets = new Uint8Array(donnees.buffer ?? donnees);
      const reponse = new Uint8Array(64);
      reponse[0] = octets[0];
      if (octets[0] !== 0x83) carte.recus.push(octets[0]);
      if (octets[0] === 0x02) reponse[1] = 1; // DAP_Connect : SWD
      if (octets[0] === 0x0a) reponse[2] = carte.redemarre ? 1 : 0; // DAP_ResetTarget
      if (octets[0] === 0x8a && carte.refus > 0) {
        carte.refus -= 1;
        reponse[1] = 1;
      }
      if (octets[0] === 0x8c) carte.flash.push(...octets.subarray(2, 2 + octets[1]));
      if (octets[0] === 0x9f && carte.version) reponse.set(carte.version, 1);
      if (octets[0] === 0x83) {
        carte.lectures += 1;
        if (carte.enPanne) throw new Error('A transfer error has occurred.');
        const lus = carte.aEnvoyer.splice(0, OCTETS_PAR_LECTURE);
        reponse[1] = lus.length;
        reponse.set(lus, 2);
      }
      const lecteur = lecteurs.shift();
      if (lecteur) lecteur.resolve(reponse);
      else reponses.push(reponse);
      return { status: 'ok', bytesWritten: 64 };
    },
    async transferIn() {
      const reponse =
        reponses.shift() ??
        (await new Promise((resolve, reject) => lecteurs.push({ resolve, reject })));
      return { status: 'ok', data: new DataView(reponse.buffer) };
    },
  };
  return carte;
}

// Une page laissée ouverte (son rafraîchissement, une boucle de lecture)
// empêcherait la fin des tests.
const pages = [];
const minuteries = [];
const vraiIntervalle = globalThis.setInterval;
after(() => {
  minuteries.forEach(clearInterval);
  for (const page of pages) page.fermerOnglet();
});

// Élément du document. compte.ecrits : caractères écrits dans la page.
class FauxElement {
  constructor(compte) {
    this.compte = compte;
  }
  #texte = '';
  enfants = [];
  parent = null;
  scrollTop = 0;
  clientHeight = 100;

  get textContent() {
    return this.#texte + this.enfants.map((enfant) => enfant.textContent).join('');
  }
  set textContent(texte) {
    this.replaceChildren();
    this.#texte = texte;
    this.compte.ecrits += texte.length;
  }
  // Vingt points par ligne.
  get scrollHeight() {
    return Math.max(100, 20 * (this.textContent.split('\n').length - 1));
  }
  get childElementCount() {
    return this.enfants.length;
  }
  get firstElementChild() {
    return this.enfants[0] ?? null;
  }
  append(...enfants) {
    for (const enfant of enfants) {
      if (typeof enfant === 'string') {
        this.#texte += enfant;
        this.compte.ecrits += enfant.length;
      } else {
        enfant.parent = this;
        this.enfants.push(enfant);
      }
    }
  }
  remove() {
    this.parent.enfants.splice(this.parent.enfants.indexOf(this), 1);
  }
  replaceChildren() {
    this.#texte = '';
    this.enfants = [];
  }
  addEventListener(nom, fn) {
    this[nom] = fn;
  }
  // React les lit dès son chargement, pour savoir ce que fait le navigateur.
  style = {};
  setAttribute() {}
}

// Le script de la page reçoit son document en paramètre : les pages des tests
// précédents, encore ouvertes, écrivent dans le leur et pas dans la suivante.
const lancerPage = new Function(
  'document',
  await readFile(new URL('../.devcontainer/source/flasher/dist/app.js', import.meta.url), 'utf8'),
);

// Charge une page neuve ; cartes : les appareils déjà autorisés ; fichiers : ce
// que donne le serveur, par chemin (objet pour du JSON, Uint8Array sinon).
async function ouvrirPage(cartes, fichiers = {}) {
  const elements = {};
  const compte = { ecrits: 0 };
  const element = (id) => (elements[id] ??= new FauxElement(compte));
  const evenements = {};
  globalThis.window = globalThis;
  globalThis.top = globalThis;
  globalThis.self = globalThis;
  globalThis.document = { getElementById: element, createElement: () => new FauxElement(compte) };
  globalThis.addEventListener = (nom, fn) => {
    evenements[nom] = fn;
  };
  globalThis.requestAnimationFrame = (fn) => setTimeout(fn, 0);
  globalThis.fetch = async (chemin) => {
    const contenu = fichiers[chemin];
    if (contenu === undefined) return { ok: false };
    return { ok: true, json: async () => contenu, arrayBuffer: async () => contenu.slice().buffer };
  };
  const periodiques = []; // ce que la page fait à intervalle régulier
  globalThis.setInterval = (...args) => {
    periodiques.push(args[0]);
    const id = vraiIntervalle(...args);
    minuteries.push(id);
    return id;
  };
  Object.defineProperty(globalThis, 'navigator', {
    configurable: true,
    value: {
      usb: {
        getDevices: async () => cartes,
        requestDevice: async () => cartes[0],
        addEventListener: (nom, fn) => {
          evenements[`usb ${nom}`] = fn;
        },
      },
    },
  });
  lancerPage(globalThis.document);
  const page = {
    element,
    ecrits: () => compte.ecrits,
    etat: () => element('etat').textContent,
    message: () => element('message').textContent,
    texte: () => element('console').textContent,
    debrancher: (device) => evenements['usb disconnect']({ device }),
    fermerOnglet: () => evenements.pagehide(),
    // Ce que ses minuteries feront un jour, tout de suite.
    rafraichir: () => periodiques.forEach((fn) => fn()),
    async connecter() {
      element('connecter').click();
      await jusqua(() => page.etat() === 'Carte connectée', 'connexion');
      await jusqua(() => element('deconnecter').disabled === false, 'bouton « Déconnecter »');
    },
  };
  pages.push(page);
  return page;
}

// Remplit la console au-delà des 2000 lignes gardées.
async function remplir(page, carte) {
  carte.ecrire(Array.from({ length: 2100 }, (_, i) => `ligne ${i}\n`).join(''));
  await jusqua(() => page.texte().includes('ligne 2099'), 'console pleine');
}

// Rien ne lit plus la carte.
async function verifierSilence(carte) {
  await attendre(100);
  const lectures = carte.lectures;
  await attendre(200);
  assert.equal(carte.lectures, lectures, 'la carte est encore lue');
}

test('carte qui ne répond pas : message, et connexion possible ensuite', async () => {
  const carte = fausseCarte('0839A');
  carte.muette = true;
  const page = await ouvrirPage([carte]);
  page.element('connecter').click();
  await jusqua(() => page.message() !== '', 'message');
  assert.match(page.message(), /^La carte ne répond pas/);
  await jusqua(() => !page.element('connecter').disabled, 'bouton « Connecter »');
  assert.notEqual(page.etat(), 'Carte connectée');
  assert.equal(carte.opened, false);
  carte.muette = false;
  await page.connecter();
});

test('une autre carte débranchée ne change rien', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  page.debrancher(fausseCarte('9904B'));
  assert.equal(page.etat(), 'Carte connectée');
  assert.equal(page.element('deconnecter').disabled, false);
  carte.ecrire('toujours là\n');
  await jusqua(() => page.texte().includes('toujours là'), 'console');
  page.element('deconnecter').click();
  await jusqua(() => page.etat() === 'Carte non connectée', 'déconnexion');
  await jusqua(() => !carte.opened, 'interface rendue');
  await verifierSilence(carte);
});

test('la carte connectée débranchée : message, et plus de lecture', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  page.debrancher(carte);
  assert.equal(page.etat(), 'Carte non connectée');
  assert.match(page.message(), /débranchée/);
  await verifierSilence(carte);
});

test('une erreur de lecture rend la carte, puis la reconnexion marche', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  carte.enPanne = true;
  await jusqua(() => page.etat() === 'Carte non connectée', 'perte');
  assert.equal(carte.opened, false, 'interface USB rendue');
  assert.notEqual(page.message(), '');
  await verifierSilence(carte);
  carte.enPanne = false;
  await page.connecter();
  carte.ecrire('de retour\n');
  await jusqua(() => page.texte().includes('de retour'), 'console');
});

test('les octets en attente sont lus sans pause entre deux lectures', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  // 200 lectures : 2 s avec une pause de 10 ms après chacune.
  const lignes = Array.from({ length: 200 }, (_, i) => `é${i}`.padEnd(60, '.'));
  const debut = Date.now();
  carte.ecrire(lignes.join('\n') + '\n');
  await jusqua(() => page.texte().includes('é199'), 'console');
  assert.ok(Date.now() - debut < 1500, `${Date.now() - debut} ms`);
  assert.equal(page.texte(), lignes.join('\n') + '\n');
});

test('console pleine : un rafraîchissement n’écrit que les nouvelles lignes', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  await remplir(page, carte);
  const avant = page.ecrits();
  carte.ecrire('une de plus\n');
  await jusqua(() => page.texte().includes('une de plus'), 'console');
  assert.ok(page.ecrits() - avant < 100, `${page.ecrits() - avant} caractères`);
  const lignes = page.texte().split('\n');
  assert.equal(lignes.length, 2001); // 2000 lignes, chacune avec sa fin
  assert.equal(lignes[0], 'ligne 101');
});

test('console : le défilement suit, sauf si l’élève est remonté', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  await remplir(page, carte);
  const console_ = page.element('console');
  assert.equal(console_.scrollTop, console_.scrollHeight);
  console_.scrollTop = 500;
  carte.ecrire('plus bas\n');
  await jusqua(() => page.texte().includes('plus bas'), 'console');
  assert.equal(console_.scrollTop, 500);
});

test('effacer : la console se vide, puis ne montre que la suite', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  carte.ecrire('avant\n');
  await jusqua(() => page.texte().includes('avant'), 'console');
  page.element('effacer').click();
  await jusqua(() => page.texte() === '', 'effacement');
  carte.ecrire('après\n');
  await jusqua(() => page.texte() !== '', 'console');
  assert.equal(page.texte(), 'après\n');
});

test('console : un texte sans retour à la ligne s’affiche, puis continue sur place', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  carte.ecrire('21 ');
  await jusqua(() => page.texte() === '21 ', 'début de ligne');
  carte.ecrire('22 ');
  await jusqua(() => page.texte() === '21 22 ', 'suite');
  assert.equal(page.element('console').childElementCount, 1);
  carte.ecrire('23\nautre\nfin');
  await jusqua(() => page.texte() === '21 22 23\nautre\nfin', 'fin de ligne');
  carte.ecrire('\n');
  await jusqua(() => page.texte() === '21 22 23\nautre\nfin\n', 'dernière ligne');
  assert.equal(page.element('console').childElementCount, 3);
  page.element('effacer').click();
  carte.ecrire('après');
  await jusqua(() => page.texte() === 'après', 'effacement');
});

test('console pleine de texte sans retour à la ligne : chaque écriture reste courte', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  carte.ecrire('mesure 21 ; '.repeat(1000));
  await jusqua(() => page.texte().length >= 12000, 'console');
  const avant = page.ecrits();
  carte.ecrire('fin');
  await jusqua(() => page.texte().endsWith('fin'), 'suite');
  assert.ok(page.ecrits() - avant < 100, `${page.ecrits() - avant} caractères`);
});

test('onglet fermé : lecture arrêtée et interface rendue', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  page.fermerOnglet();
  await jusqua(() => !carte.opened, 'interface rendue');
  await verifierSilence(carte);
});

const BIN = Uint8Array.from({ length: 1000 }, (_, i) => i % 251);
const PROGRAMME = {
  '/firmware.bin': BIN,
  '/firmware.json': { programme: 'src', date: '2026-12-29T10:00:00Z', taille: BIN.length },
};

async function televerser(page) {
  await jusqua(() => page.element('televerser').disabled === false, 'bouton « Téléverser »');
  page.element('televerser').click();
  await jusqua(() => !/en cours/.test(page.message()), 'téléversement');
}

test('téléverser : le programme entier est écrit, puis la console reprend', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte], PROGRAMME);
  await page.connecter();
  await televerser(page);
  assert.equal(page.message(), 'Programme téléversé.');
  assert.deepEqual(carte.flash, [...BIN]);
  assert.equal(page.element('progression').value, 1);
  assert.ok(!carte.recus.includes(0x0a), 'le DAPLink redémarre déjà la carte');
  carte.ecrire('démarré\n');
  await jusqua(() => page.texte().includes('démarré'), 'console');
});

test('téléverser : un flux d’écriture resté ouvert est fermé, puis réessayé', async () => {
  const carte = fausseCarte('0839A');
  carte.refus = 1;
  const page = await ouvrirPage([carte], PROGRAMME);
  await page.connecter();
  await televerser(page);
  assert.equal(page.message(), 'Programme téléversé.');
  assert.deepEqual(carte.flash, [...BIN]);
});

test('téléverser : refusé par la carte, message en français', async () => {
  const carte = fausseCarte('0839A');
  carte.refus = 9;
  const page = await ouvrirPage([carte], PROGRAMME);
  await page.connecter();
  await televerser(page);
  assert.match(page.message(), /^Le téléversement a échoué : réessayez/);
  assert.equal(page.etat(), 'Carte connectée');
  assert.equal(page.element('televerser').disabled, false);
});

test('téléverser : un programme recompilé entre-temps n’est pas envoyé', async () => {
  const carte = fausseCarte('0839A');
  const fichiers = { ...PROGRAMME };
  const page = await ouvrirPage([carte], fichiers);
  await page.connecter();
  await jusqua(() => page.element('televerser').disabled === false, 'bouton « Téléverser »');
  fichiers['/firmware.bin'] = BIN.slice(0, 500);
  await televerser(page);
  assert.match(page.message(), /^Le programme vient de changer/);
  assert.deepEqual(carte.flash, []);
});

test('une page restée ouverte n’écrit pas dans la suivante', async () => {
  const jamaisConnectee = await ouvrirPage([fausseCarte('9904B')], PROGRAMME);
  const page = await ouvrirPage([fausseCarte('0839A')], PROGRAMME);
  await page.connecter();
  await jusqua(() => page.element('televerser').disabled === false, 'bouton « Téléverser »');
  jamaisConnectee.rafraichir();
  await attendre(20);
  assert.equal(page.element('televerser').disabled, false);
  assert.equal(page.etat(), 'Carte connectée');
});

test('redémarrer : dit si le DAPLink l’a fait', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  page.element('redemarrer').click();
  await jusqua(() => page.message() !== '', 'message');
  assert.match(page.message(), /^Carte redémarrée/);
  carte.redemarre = false;
  page.element('redemarrer').click();
  await jusqua(() => /trop ancien/.test(page.message()), 'DAPLink ancien');
  assert.equal(page.element('redemarrer').disabled, false);
});

test('mise à jour du DAPLink : proposée à une STeaMi ancienne, pas à une carte à jour', async () => {
  const fichiers = {
    '/daplink/firmware.json': { release: '2026-12-25.6', numero: 6, date: 20261225 },
  };
  const version = (numero, date) => {
    const vue = new DataView(new ArrayBuffer(12));
    [0x53, 0x54, 0x4d, 0x31].forEach((octet, i) => vue.setUint8(i, octet));
    vue.setUint32(4, numero, true);
    vue.setUint32(8, date, true);
    return new Uint8Array(vue.buffer);
  };
  for (const [serie, octets, cache] of [
    ['0839A', null, false],
    ['0839A', version(6, 20261126), false],
    ['0839A', version(6, 20261225), true],
    ['9904B', null, true],
  ]) {
    const carte = fausseCarte(serie);
    carte.version = octets;
    const page = await ouvrirPage([carte], fichiers);
    page.element('maj-daplink').hidden = true;
    await page.connecter();
    if (serie === '0839A') await jusqua(() => carte.recus.includes(0x9f), 'version lue');
    await attendre(50);
    assert.equal(page.element('maj-daplink').hidden, cache, `${serie} ${octets}`);
    page.fermerOnglet();
  }
});
