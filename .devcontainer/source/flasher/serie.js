// Lecture du port série de la carte : la boucle de carte.mjs
// (@steamicc/board-connection, dépôt micropython-steami-editor), reprise ici
// parce que la page est servie sans outil de construction.
//
// Pas startSerialRead() de DAP.js : startSerialRead(10) lit au plus 62 octets
// toutes les 10 ms, moins vite que la carte n'écrit à 115 200 bauds, et le
// DAPLink perd alors des données (« <DAPLink:Overflow> »). Ici, la lecture
// suivante part tout de suite tant que des octets arrivent.

// Attente avant de relire quand la carte n'a rien envoyé.
export const PAUSE_LECTURE_MS = 5;

// Lit la connexion DAP.js jusqu'à arreter(). recevoir(texte) reçoit le texte
// décodé en continu : un caractère peut être coupé entre deux lectures.
// surErreur(err) : une lecture a échoué, la boucle est finie.
// Renvoie { arreter } : arreter() rend une promesse résolue après la lecture en
// cours, qui ne rejette jamais ; une erreur survenue après son appel est ignorée.
export function lireSerie(connexion, { recevoir, surErreur }) {
  const decodeur = new TextDecoder('utf-8');
  let arret = false;
  let minuterie = null;
  let reveil = null;

  const pause = () =>
    new Promise((resolve) => {
      if (arret) {
        resolve();
        return;
      }
      reveil = resolve;
      minuterie = setTimeout(resolve, PAUSE_LECTURE_MS);
    });

  const fin = (async () => {
    try {
      while (!arret) {
        const octets = await connexion.serialRead();
        if (octets?.byteLength) {
          const texte = decodeur.decode(octets, { stream: true });
          if (texte && !arret) recevoir(texte);
        } else {
          await pause();
        }
      }
    } catch (err) {
      if (!arret) surErreur(err);
    }
  })();

  return {
    arreter() {
      arret = true;
      clearTimeout(minuterie);
      reveil?.();
      return fin;
    },
  };
}
