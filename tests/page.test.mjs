// Tests de la page « Téléverser » entière (app.js) : le vrai code et le vrai
// DAP.js embarqué, avec un faux document et une fausse carte WebUSB.
// Lancer : node --test tests/page.test.mjs
import { after, test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

globalThis.DAPjs = createRequire(import.meta.url)(
  '../.devcontainer/source/flasher/vendor/dap.umd.js',
);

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
      if (octets[0] === 0x02) reponse[1] = 1; // DAP_Connect : SWD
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

// Élément du document. FauxElement.ecrits : caractères écrits dans la page.
class FauxElement {
  static ecrits = 0;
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
    FauxElement.ecrits += texte.length;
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
        FauxElement.ecrits += enfant.length;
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
}

let numero = 0;
// Charge une page neuve ; cartes : les appareils déjà autorisés.
async function ouvrirPage(cartes) {
  const elements = {};
  const element = (id) => (elements[id] ??= new FauxElement());
  const evenements = {};
  globalThis.window = globalThis;
  globalThis.top = globalThis;
  globalThis.self = globalThis;
  globalThis.document = { getElementById: element, createElement: () => new FauxElement() };
  globalThis.addEventListener = (nom, fn) => {
    evenements[nom] = fn;
  };
  globalThis.requestAnimationFrame = (fn) => setTimeout(fn, 0);
  globalThis.fetch = async () => ({ ok: false });
  globalThis.setInterval = (...args) => {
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
  numero += 1;
  await import(`../.devcontainer/source/flasher/app.js?page=${numero}`);
  const page = {
    element,
    etat: () => element('etat').textContent,
    message: () => element('message').textContent,
    texte: () => element('console').textContent,
    debrancher: (device) => evenements['usb disconnect']({ device }),
    fermerOnglet: () => evenements.pagehide(),
    async connecter() {
      element('connecter').click();
      await jusqua(() => page.etat() === 'Carte connectée', 'connexion');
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
  assert.equal(page.etat(), 'Carte non connectée');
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
  assert.equal(carte.opened, false);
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
  const avant = FauxElement.ecrits;
  carte.ecrire('une de plus\n');
  await jusqua(() => page.texte().includes('une de plus'), 'console');
  assert.ok(FauxElement.ecrits - avant < 100, `${FauxElement.ecrits - avant} caractères`);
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
  const avant = FauxElement.ecrits;
  carte.ecrire('fin');
  await jusqua(() => page.texte().endsWith('fin'), 'suite');
  assert.ok(FauxElement.ecrits - avant < 100, `${FauxElement.ecrits - avant} caractères`);
});

test('onglet fermé : lecture arrêtée et interface rendue', async () => {
  const carte = fausseCarte('0839A');
  const page = await ouvrirPage([carte]);
  await page.connecter();
  page.fermerOnglet();
  assert.equal(carte.opened, false);
  await verifierSilence(carte);
});
