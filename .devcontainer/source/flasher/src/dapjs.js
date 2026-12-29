// Le paquet commun attend DAP.js dans la page (global DAPjs) : le lui donner
// évite un second fichier à charger. À importer avant de se connecter.
import * as DAPjs from 'dapjs';

globalThis.DAPjs = DAPjs;
