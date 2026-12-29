// Fonctions pures de la page « Téléverser » (sans DOM, testables avec node).
import { ECHECS } from '@steamicc/board-connection/dits';

// Page du wiki qui donne la règle udev, en lien sous le message d'accès refusé.
export const URL_REGLES_UDEV = 'https://wiki.steami.cc/docs/software/linux-udev';

const REBRANCHER = 'débranchez la batterie et le câble, puis rebranchez-les.';
const DEBRANCHEE = 'La carte a été débranchée.';

// Les phrases de cette page, par code du paquet (dits.mjs) : les siennes parlent
// des boutons du wiki. Un code absent d'ici garde la phrase du paquet.
const PHRASES = {
  'acces-refuse': () =>
    'Accès à la carte refusé par le système. Sous Linux, il manque sans doute la règle udev de la carte : ' +
    'voir la page « Linux : accès à la carte » du wiki (lien ci-dessous). ' +
    'Sinon, un autre programme ou onglet utilise la carte (Arduino IDE, wiki…) : fermez-le, puis réessayez.',
  'deja-utilisee': () =>
    'La carte est déjà utilisée par un autre onglet ou un autre programme ' +
    "(un onglet du wiki connecté, l'Arduino IDE…) : cliquez sur « Déconnecter » dans l'autre onglet, " +
    'ou fermez-le, puis réessayez.',
  // DAPLink muet, ou encore décalé après la resynchronisation.
  'daplink-decale': () =>
    `La carte ne répond pas : réessayez de vous connecter. Si cela persiste, ${REBRANCHER}`,
  'sans-carte': () => 'Aucune carte connectée : cliquez sur « Connecter la carte ».',
  debranchee: () => DEBRANCHEE,
  'debranchee-usb': () => DEBRANCHEE,
  transfert: () =>
    'La carte a été débranchée ou elle est utilisée par un autre onglet : rebranchez-la, puis réessayez.',
  echec: ({ etape, brut }) =>
    `${ECHECS[etape]} : réessayez. Si cela persiste, ${REBRANCHER} (${brut})`,
};

// erreur : une ErreurLecteur du paquet, ou celle de son état ({ message, dit }).
export function phraseErreur({ message, dit }) {
  return PHRASES[dit?.code]?.(dit.donnees ?? {}) ?? message;
}

// Résultat du bouton « Redémarrer la carte » : ok est ce que renvoie carte.redemarrer().
// Un DAPLink sans le correctif de steamicc/DAPLink#10 (avant la release
// 2026-11-25) répond que le redémarrage n'a pas eu lieu.
export function messageRedemarrage(ok) {
  if (ok) return 'Carte redémarrée : le programme repart du début.';
  return (
    'Cette carte ne sait pas redémarrer depuis la page : son DAPLink est trop ancien. ' +
    'Débranchez-la puis rebranchez-la, ou mettez à jour son DAPLink.'
  );
}

// Phrase du bandeau : quel programme est prêt à être téléversé.
export function resumeProgramme(json) {
  if (!json) return 'Aucun programme compilé : lancez steami-compiler';
  const ko = Math.round(json.taille / 1024);
  const date = new Date(json.date);
  const quand = Number.isNaN(date.getTime())
    ? json.date
    : date.toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'medium' });
  return `Programme prêt : ${json.programme}, ${ko} Ko, compilé le ${quand}`;
}

// Texte de l'encart quand la page ne peut pas parler USB : etat vient de
// etatWebUSB du paquet ('iframe' ou 'absent'). Le plan B est le glisser-déposer de
// firmware.bin sur le lecteur STEAMI ; steami-copier ne touche jamais à la carte.
const GLISSER =
  "Clic droit sur .steami/firmware.bin dans l'explorateur du Codespace → Download, puis glissez le fichier sur le lecteur STEAMI (le disque qui apparaît quand la carte est branchée).";

export function texteEncart(etat) {
  if (etat === 'iframe') {
    return (
      "Cette page est affichée dans un aperçu, où l'USB est interdit. " +
      "Ouvrez-la dans un onglet de Chrome ou Edge : onglet Ports, globe de la ligne « Téléverser » (ou l'adresse affichée par steami-televerser). " +
      'Sinon : ' +
      GLISSER
    );
  }
  return 'Ce navigateur ne sait pas parler à la carte en USB. Utilisez Chrome ou Edge. Sinon : ' + GLISSER;
}

export function texteMiseAJour(release) {
  return `Une mise à jour du DAPLink de cette carte est disponible (release ${release}).`;
}
