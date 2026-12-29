// Les modules Jacdac branchés sur la carte et leurs valeurs en direct : le
// tableau du wiki. Lire la carte partage la liaison USB avec la console : ne le
// faire que quand la section est ouverte.
import React from 'react';
import { createRoot } from 'react-dom/client';
import ModulesJacdac from '@steamicc/docusaurus-steami/tableau-jacdac/modules';

const TEXTES = {
  sansCarte: 'Branchez la carte en USB, puis cliquez sur « Connecter la carte ».',
  sansProgramme:
    'Le programme de la carte ne parle à aucun module Jacdac. Téléversez un programme qui en utilise.',
  aucunModule: 'Le programme de la carte est prêt. Branchez un module Jacdac pour le voir ici.',
};

// Le tableau prend ses couleurs dans l'attribut data-theme, comme sur le wiki.
function suivreTheme() {
  const sombre = window.matchMedia('(prefers-color-scheme: dark)');
  const appliquer = () => {
    document.documentElement.dataset.theme = sombre.matches ? 'dark' : 'light';
  };
  sombre.addEventListener('change', appliquer);
  appliquer();
}

// section : un <details> ; endroit : l'élément qui reçoit le tableau.
export function brancherJacdac(section, endroit) {
  let racine = null;
  section.addEventListener('toggle', () => {
    if (!racine) {
      if (!section.open) return;
      suivreTheme();
      racine = createRoot(endroit);
    }
    racine.render(section.open ? <ModulesJacdac textes={TEXTES} /> : null);
  });
}
