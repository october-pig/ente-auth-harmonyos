// Public synthetic vectors only. Executes byte-identical production ArkTS.
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { assert, assertEquals, assertRejects, describe, it } from '../framework.mjs';
const { Bip39 } = await import('../gen/entry/src/main/ets/account/Bip39.ts');
const { BIP39_ENGLISH_WORDS: words } = await import('../gen/entry/src/main/ets/account/Bip39Words.ts');
const { vectors } = JSON.parse(readFileSync(new URL('../fixtures/bip39-1.0.6.json', import.meta.url)));
const recovery = vectors.find(v => v.entropy === '00'.repeat(32));

describe('BIP39 canonical data and pinned dependency vectors', () => {
  it('canonical list: count, nonempty, uniqueness, ordering, representative entries and hash', () => {
    assertEquals(words.length, 2048);
    assert(words.every(w => /^[a-z]+$/.test(w)), 'no empty placeholders');
    assertEquals(new Set(words).size, 2048);
    assertEquals(words, [...words].sort());
    assertEquals([words[0], words[255], words[1023], words[1024], words[2047]], ['abandon', 'cable', 'lend', 'length', 'zoo']);
    assertEquals(createHash('sha256').update(words.join('\n')+'\n').digest('hex'), '2f5eed53a4727b4bf8880d8f3f199efc90e58503646d9ff8eff3a2ed3b24dbda');
  });
  vectors.forEach((v, i) => {
    it(`pinned bip39 1.0.6 public vector ${i}: entropy to mnemonic`, async () => {
      assertEquals(await Bip39.entropyToMnemonic(v.entropy), v.mnemonic);
    });
    it(`pinned bip39 1.0.6 public vector ${i}: mnemonic to entropy`, async () => {
      assertEquals(await Bip39.mnemonicToEntropy(v.mnemonic), v.entropy);
    });
  });
  it('256-bit recovery entropy produces exactly 24 words and round trips', async () => {
    const phrase = await Bip39.entropyToMnemonic(recovery.entropy);
    assertEquals(Bip39.countWords(phrase), 24);
    assertEquals(await Bip39.mnemonicToEntropy(phrase), recovery.entropy);
  });
  // Independent encoder with byte/BigInt arithmetic (production uses boolean
  // bit arrays). Cross-checked against every pinned vector above, then used for
  // the 160/224-bit sizes missing from the dependency's public vector file.
  for (const size of [16, 20, 24, 28, 32]) {
    it(`${size * 8}-bit deterministic cases match independent SHA256/BigInt encoder`, async () => {
      for (let i = 0; i < 32; i++) {
        const entropy = createHash('sha256').update(`PUBLIC_BIP39_TEST_${size}_${i}`).digest().subarray(0, size);
        const cs = size / 4;
        const checksum = createHash('sha256').update(entropy).digest()[0] >> (8-cs);
        let value = (BigInt('0x'+entropy.toString('hex')) << BigInt(cs)) | BigInt(checksum);
        const expected = [];
        for (let j = 0; j < (size*8+cs)/11; j++) { expected.unshift(words[Number(value & 2047n)]); value >>= 11n; }
        const mnemonic = expected.join(' ');
        assertEquals(await Bip39.entropyToMnemonic(entropy.toString('hex')), mnemonic);
        assertEquals(await Bip39.mnemonicToEntropy(mnemonic), entropy.toString('hex'));
      }
    });
  }
});

describe('BIP39 strict validation and intentional ASCII whitespace normalization', () => {
  it('normalizes ordinary spaces, tabs and newlines without changing words', async () => {
    assertEquals(await Bip39.mnemonicToEntropy(' \t'+recovery.mnemonic.split(' ').join('  \t\r\n')+'\n '), recovery.entropy);
  });
  it('rejects checksum-bit corruption (all zero indices)', async () => {
    let error;
    try { await Bip39.mnemonicToEntropy(Array(24).fill('abandon').join(' ')); } catch (e) { error = e; }
    assertEquals(error?.message, 'Invalid mnemonic checksum');
  });
  it('rejects a known-word substitution with wrong checksum', async () => {
    await assertRejects(() => Bip39.mnemonicToEntropy(recovery.mnemonic.replace(/^abandon/, 'ability')), 'checksum');
  });
  it('unknown word failure never returns partial entropy or includes input', async () => {
    const marker = 'PRIVATE_INPUT_MARKER';
    let result, rejected = false;
    try { result = await Bip39.mnemonicToEntropy(recovery.mnemonic.replace(/^abandon/, marker)); }
    catch (e) { rejected = true; assert(!e.message.includes(marker), 'error must not echo recovery input'); }
    assert(rejected);
    assertEquals(result, undefined);
  });
  for (const n of [0, 3, 11, 13, 23, 25, 27]) {
    it(`rejects invalid mnemonic length ${n}`, async () => {
      await assertRejects(() => Bip39.mnemonicToEntropy(Array(n).fill('abandon').join(' ')));
    });
  }
  for (const [label, phrase] of [
    ['uppercase', recovery.mnemonic.toUpperCase()],
    ['mixed case', recovery.mnemonic.replace(/^a/, 'A')],
    ['accent', recovery.mnemonic.replace(/^a/, '\u00e1')],
    ['fullwidth', recovery.mnemonic.replace(/^a/, '\uff41')],
    ['zero width', recovery.mnemonic.replace(/^a/, 'a\u200b')],
    ['unicode separator', recovery.mnemonic.replaceAll(' ', '\u3000')],
  ]) {
    it(`rejects ${label} without case folding or Unicode repair`, async () => {
      await assertRejects(() => Bip39.mnemonicToEntropy(phrase));
    });
  }
  for (const [label, entropy] of [
    ['odd hex', '00'.repeat(32)+'0'], ['nonhex', 'zz'.repeat(32)],
    ['partial hex', '0g'.repeat(32)], ['short', '00'.repeat(15)],
    ['long', '00'.repeat(33)], ['wrong byte count', '00'.repeat(17)],
  ]) {
    it(`rejects ${label} entropy before conversion`, async () => {
      await assertRejects(() => Bip39.entropyToMnemonic(entropy));
    });
  }
});
