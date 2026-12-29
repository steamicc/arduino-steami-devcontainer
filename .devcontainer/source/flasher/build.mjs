// Fabrique la page dans dist/ : un seul app.js, avec le paquet commun et DAP.js,
// et son app.css, pour qu'elle marche sans réseau et sans node_modules.
import { cp, mkdir, rm } from 'node:fs/promises';
import { build } from 'esbuild';

const ici = (chemin) => new URL(chemin, import.meta.url).pathname;

await rm(ici('dist'), { recursive: true, force: true });
await build({
  entryPoints: [ici('src/app.js')],
  outdir: ici('dist'),
  bundle: true,
  format: 'esm',
  target: 'es2022',
  charset: 'utf8',
  jsx: 'transform',
  define: { 'process.env.NODE_ENV': '"production"' },
  minify: true,
  logLevel: 'info',
});
for (const fichier of ['index.html', 'favicon.svg', 'logo.svg']) {
  await cp(ici(`src/${fichier}`), ici(`dist/${fichier}`));
}

// Les licences de ce que app.js contient.
await mkdir(ici('dist/licences'));
for (const paquet of ['dapjs', '@steamicc/board-connection', 'react']) {
  const nom = paquet.split('/').at(-1);
  await cp(ici(`node_modules/${paquet}/LICENSE`), ici(`dist/licences/${nom}.txt`));
}
