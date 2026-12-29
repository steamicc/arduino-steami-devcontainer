// Tampon de lignes pour la console série : le flux arrive par morceaux
// arbitraires, on ne rend que des lignes complètes.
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
    const morceaux = (this.#reste + texte).split('\n');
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

  get lignes() {
    return [...this.#lignes];
  }
}
