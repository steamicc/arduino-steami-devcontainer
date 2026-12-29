// Affiche un TamponLignes dans la page, sans retarder la lecture série : le
// DAPLink ne garde que 512 octets, soit 44 ms à 115 200 bauds. Tout réécrire à
// chaque image prenait plus que cela sur un ordinateur lent, une fois le tampon
// plein, et des caractères se perdaient. D'où un élément par ligne : un
// rafraîchissement n'écrit que les nouvelles lignes et retire les plus anciennes.

export const PERIODE_MS = 100;

export class VueConsole {
  #element;
  #tampon;
  #montrees = 0; // lignes du tampon déjà passées par la page, depuis le début
  #enCours = null; // élément de la ligne en cours, le dernier de la console
  #minuterie = null;

  constructor(element, tampon) {
    this.#element = element;
    this.#tampon = tampon;
  }

  // Le tampon a reçu du texte : rafraîchit dans PERIODE_MS au plus.
  planifier() {
    this.#minuterie ??= setTimeout(() => {
      this.#minuterie = null;
      this.#rafraichir();
    }, PERIODE_MS);
  }

  vider() {
    this.#tampon.vider();
    this.#montrees = this.#tampon.total;
    this.#enCours = null;
    this.#element.replaceChildren();
  }

  #rafraichir() {
    const element = this.#element;
    const nouvelles = this.#tampon.depuis(this.#montrees).map((ligne) => `${ligne}\n`);
    const { enCours } = this.#tampon;
    this.#montrees = this.#tampon.total;
    if (!nouvelles.length && !enCours) return;
    // Le défilement suit, sauf si l'élève est remonté.
    const colle = element.scrollTop + element.clientHeight >= element.scrollHeight - 4;
    if (this.#enCours) {
      // La ligne en cours s'allonge, ou devient la première des nouvelles.
      const finie = nouvelles.shift();
      prolonger(this.#enCours, finie ?? enCours);
      if (finie) this.#enCours = null;
    }
    const surplus = element.childElementCount + nouvelles.length - this.#tampon.maxLignes;
    for (let i = 0; i < surplus && element.firstElementChild; i++) {
      element.firstElementChild.remove();
    }
    element.append(...nouvelles.map(creerLigne));
    if (enCours && !this.#enCours) {
      this.#enCours = creerLigne(enCours);
      element.append(this.#enCours);
    }
    if (colle) element.scrollTop = element.scrollHeight;
  }
}

function creerLigne(texte) {
  const ligne = document.createElement('div');
  // Le retour à la ligne, gardé, donne sa hauteur à une ligne vide.
  ligne.textContent = texte;
  return ligne;
}

// Ajoute la suite au texte de la ligne, sans défaire une sélection en cours.
function prolonger(ligne, texte) {
  const montre = ligne.textContent;
  if (texte === montre) return;
  if (texte.startsWith(montre)) ligne.append(texte.slice(montre.length));
  else ligne.textContent = texte;
}
