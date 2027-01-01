// Import authoritative data only; never create or manually repair words.
import { readFileSync, writeFileSync } from 'node:fs';
import { resolve, join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const dir = resolve(process.argv[2] ?? '.cache/bip39-authority/bip39-1.0.6');
const sha = data => createHash('sha256').update(data).digest('hex');
const archiveSha256 = 'de1ee27ebe7d96b84bb3a04a4132a0a3007dcdd5ad27dd14aa87a29d97c45edc';
if (sha(readFileSync(dir+'.tar.gz')) !== archiveSha256) throw new Error('Archive differs from pinned Ente lock');
const source = readFileSync(join(dir, 'lib/src/wordlists/english.dart'), 'utf8');
const words = [...source.matchAll(/"([a-z]+)"/g)].map(m => m[1]);
if (words.length !== 2048 || sha(words.join('\n')+'\n') !== '2f5eed53a4727b4bf8880d8f3f199efc90e58503646d9ff8eff3a2ed3b24dbda') {
  throw new Error('Wordlist differs from canonical data');
}
const header = '/**\n * BIP39 English wordlist from Dart bip39 1.0.6, pinned by Ente.\n * Copyright 2018, anicdh. BSD-3-Clause; see third_party/bip39/LICENSE.\n * Provenance and deterministic hash: third_party/bip39/README.md.\n */\n';
writeFileSync(join(root,'entry/src/main/ets/account/Bip39Words.ets'), header+
  'export const BIP39_ENGLISH_WORDS: string[] = [\n'+words.map(w => `  "${w}"`).join(',\n')+'\n];\n');
const vectorSource = readFileSync(join(dir,'test/vectors.json'));
if (sha(vectorSource) !== 'df5c245323b332f7c2d43434e779a4a4f1fca892bb48b1d8f1636015bc3f9ae7') {
  throw new Error('Vectors differ from pinned package');
}
const vectors = JSON.parse(vectorSource.toString('utf8')).english.map(v => ({entropy:v[0], mnemonic:v[1]}));
writeFileSync(join(root,'tools/host-tests/fixtures/bip39-1.0.6.json'), JSON.stringify({
  source:'https://pub.dev/api/archives/bip39-1.0.6.tar.gz', archiveSha256, vectors,
}, null, 2)+'\n');
console.log('Imported 2048 canonical words and 24 public vectors');
