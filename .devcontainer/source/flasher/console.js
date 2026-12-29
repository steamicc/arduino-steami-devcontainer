// Tampon de lignes pour la console série : le flux arrive par morceaux
// arbitraires. La ligne en cours est montrée aussi : un croquis peut ne jamais
// écrire de retour à la ligne (Serial.print()).

// Au-delà, une ligne est coupée : sans cela, un texte sans retour à la ligne
// grossirait sans limite.
export const LONGUEUR_MAX = 2000;

export class TamponLignes {
  #maxLignes;
  #lignes = [];
  #reste = '';
  #total = 0; // lignes complétées depuis le début, retirées et vidées comprises

  constructor(maxLignes = 2000) {
    this.#maxLignes = maxLignes;
  }

  // Ajoute un morceau de texte et renvoie les lignes qu'il vient de compléter.
  ajouter(texte) {
    const morceaux = (this.#reste + texte).split('\n').flatMap(couper);
    this.#reste = morceaux.pop();
    this.#lignes.push(...morceaux);
    this.#total += morceaux.length;
    if (this.#lignes.length > this.#maxLignes) {
      this.#lignes.splice(0, this.#lignes.length - this.#maxLignes);
    }
    return morceaux;
  }

  vider() {
    this.#lignes = [];
    this.#reste = '';
  }

  get maxLignes() {
    return this.#maxLignes;
  }

  get total() {
    return this.#total;
  }

  // Les lignes gardées, complétées après la numéro `vues` (une valeur de total).
  depuis(vues) {
    return this.#lignes.slice(Math.max(0, this.#lignes.length - (this.#total - vues)));
  }

  // La ligne en cours, vide juste après un retour à la ligne.
  get enCours() {
    return this.#reste;
  }

  // Les lignes complètes, puis la ligne en cours si elle a du texte.
  get lignes() {
    return this.#reste ? [...this.#lignes, this.#reste] : [...this.#lignes];
  }
}

function couper(ligne) {
  if (ligne.length <= LONGUEUR_MAX) return [ligne];
  const parties = [];
  for (let i = 0; i < ligne.length; i += LONGUEUR_MAX) {
    parties.push(ligne.slice(i, i + LONGUEUR_MAX));
  }
  return parties;
}
