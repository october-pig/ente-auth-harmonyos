// Independent libsodium fixture recipe from pinned BaseConfiguration.recover.
// HOST orchestration only: in-memory Preferences/HUKS/network models, no live account.
import { createRequire } from 'node:module';
const sodium = createRequire(import.meta.url)('libsodium-wrappers-sumo');
import { readFileSync } from 'node:fs';
import { assert, assertBytes, assertEquals, assertRejects, describe, it } from '../framework.mjs';
import { __resetPreferences, __resetRdb, preferences } from '../shims/kit-arkdata.mjs';
import { __resetHuks } from '../shims/kit-huks.mjs';
import { resetHttp, setHttpHandler, requestLog } from '../shims/kit-network.mjs';
const { Configuration } = await import('../gen/entry/src/main/ets/account/Configuration.ts');
const { Bip39 } = await import('../gen/entry/src/main/ets/account/Bip39.ts');
const { KeyAttributes } = await import('../gen/entry/src/main/ets/models/KeyAttributes.ts');
const { Preferences } = await import('../gen/entry/src/main/ets/storage/Preferences.ts');
const { AuthenticatorDB } = await import('../gen/entry/src/main/ets/storage/AuthenticatorDB.ts');
const { EventBus } = await import('../gen/entry/src/main/ets/events/EventBus.ts');
const { AuthenticatorService, AccountMode } = await import('../gen/entry/src/main/ets/services/AuthenticatorService.ts');
await sodium.ready;
const cfg = Configuration.instance;
const b64 = b => Buffer.from(b).toString('base64');
const { vectors } = JSON.parse(readFileSync(new URL('../fixtures/bip39-1.0.6.json', import.meta.url)));
const vector = vectors.find(v => v.entropy === '00'.repeat(32));
const wrongVector = vectors.find(v => v.entropy === 'ff'.repeat(32));
const bytes = (n, fill) => new Uint8Array(n).fill(fill);
function fixture() {
  const master = bytes(32, 42), recovery = bytes(32, 0);
  const pair = sodium.crypto_box_seed_keypair(bytes(32, 7));
  const nonce = bytes(24, 9), nonce2 = bytes(24, 10), token = bytes(32, 255);
  const attrs = new KeyAttributes('', '', '', b64(pair.publicKey),
    b64(sodium.crypto_secretbox_easy(pair.privateKey, nonce2, master)), b64(nonce2), 0, 0,
    b64(sodium.crypto_secretbox_easy(master, nonce, recovery)), b64(nonce), '', '');
  return { master, secret: pair.privateKey, token, attrs,
    encryptedToken: b64(sodium.crypto_box_seal(token, pair.publicKey)) };
}
async function setup(existing = false) {
  EventBus.clear(); __resetPreferences(); __resetRdb(); __resetHuks(); resetHttp();
  await Preferences.init({}); await AuthenticatorDB.init({}); await cfg.init();
  const f = fixture();
  await cfg.setUserId(77); await cfg.setKeyAttributes(f.attrs); await cfg.setEncryptedToken(f.encryptedToken);
  if (existing) { await cfg.setKey(f.master); await cfg.setSecretKey(f.secret); await cfg.setToken('SYNTHETIC_EXISTING'); }
  return f;
}
async function snapshot() {
  return { prefs: await (await preferences.getPreferences({}, 'ente_auth_preferences')).getAll(),
    key: cfg.getKey(), secret: cfg.getSecretKey(), token: cfg.getToken(), revision: cfg.getAccountRevision(),
    expired: cfg.isSessionExpired(), rows: await AuthenticatorDB.getAll() };
}
function deferred() { let resolve; const promise = new Promise(r => { resolve = r; }); return {promise, resolve}; }

describe('Recovery entry and independent Ente decryption recipe', () => {
  it('mnemonic and uppercase/lowercase hex converge to identical 32-byte entropy', async () => {
    for (const v of vectors.filter(v => v.entropy.length === 64)) {
      assertEquals(await Bip39.recoveryKeyToHex(v.mnemonic), v.entropy);
      assertEquals(await Bip39.recoveryKeyToHex(v.entropy.toUpperCase()), v.entropy);
    }
  });
  it('rejects valid shorter BIP39 phrases at the Ente recovery boundary', async () => {
    for (const v of vectors.filter(v => v.entropy.length < 64)) {
      await assertRejects(() => Bip39.recoveryKeyToHex(v.mnemonic));
    }
  });
  for (const route of ['hex', 'mnemonic', 'whitespace']) {
    it(`${route}: decrypts master, secret, sealed token; durable host reload; no recovery API call`, async () => {
      const f = await setup();
      const input = route === 'hex' ? vector.entropy : route === 'whitespace'
        ? '\n '+vector.mnemonic.split(' ').join('\t\n')+'  ' : vector.mnemonic;
      await cfg.recover(input);
      assertBytes(cfg.getKey(), f.master); assertBytes(cfg.getSecretKey(), f.secret);
      assertEquals(cfg.getToken(), b64(f.token).replaceAll('+','-').replaceAll('/','_'));
      assert(cfg.hasConfiguredAccount()); assertEquals(requestLog.length, 0);
      const stored = JSON.stringify((await snapshot()).prefs);
      assert(!stored.includes(vector.mnemonic)); assert(!stored.includes(vector.entropy));
      assert(!stored.includes(b64(f.master))); assert(!stored.includes(b64(f.secret)));
      await cfg.init();
      assertBytes(cfg.getKey(), f.master); assertBytes(cfg.getSecretKey(), f.secret);
      assert(cfg.hasConfiguredAccount());
    });
  }
  for (const [label, input] of [
    ['wrong account', wrongVector.mnemonic], ['checksum', Array(24).fill('abandon').join(' ')],
    ['unknown word', vector.mnemonic.replace(/^abandon/, 'PRIVATE_INPUT_MARKER')],
    ['short valid phrase', vectors[0].mnemonic], ['malformed hex', '0g'.repeat(32)],
  ]) {
    it(`${label}: failure writes nothing and preserves existing session`, async () => {
      await setup(true); const before = await snapshot();
      await assertRejects(() => cfg.recover(input));
      assertEquals(await snapshot(), before); assertEquals(requestLog.length, 0);
    });
  }
  for (const stage of ['secret', 'token']) {
    it(`corrupt ${stage}: no partial key installation`, async () => {
      const f = await setup(true);
      if (stage === 'secret') { f.attrs.encryptedSecretKey = b64(bytes(48, 0)); await cfg.setKeyAttributes(f.attrs); }
      else await cfg.setEncryptedToken(b64(bytes(80, 0)));
      const before = await snapshot();
      await assertRejects(() => cfg.recover(vector.entropy));
      assertEquals(await snapshot(), before);
    });
  }
  it('failed attempt can be retried successfully', async () => {
    const f = await setup(); await assertRejects(() => cfg.recover(wrongVector.mnemonic));
    await cfg.recover(vector.mnemonic); assertBytes(cfg.getKey(), f.master);
  });
  it('success and invalid input emit no recovery material to logs', async () => {
    const f = await setup(); const seen = [];
    const original = [console.log, console.warn, console.error, console.info];
    for (const k of ['log','warn','error','info']) console[k] = (...args) => seen.push(args.join(' '));
    try {
      await assertRejects(() => cfg.recover(vector.mnemonic.replace(/^abandon/, 'PRIVATE_INPUT_MARKER')));
      await cfg.recover(vector.mnemonic);
    } finally { [console.log, console.warn, console.error, console.info] = original; }
    for (const secret of [vector.mnemonic, vector.entropy, b64(f.master), b64(f.secret), b64(f.token), 'PRIVATE_INPUT_MARKER']) {
      assert(!seen.join('\n').includes(secret));
    }
  });
  it('account changes during async SHA256: stale recovery cannot install credentials', async () => {
    await setup(true); const original = Bip39.sha256, entered = deferred(), gate = deferred();
    Bip39.sha256 = async b => { entered.resolve(); await gate.promise; return original(b); };
    try {
      const pending = cfg.recover(vector.mnemonic); const rejection = assertRejects(() => pending);
      await entered.promise; await cfg.setUserId(88); const before = await snapshot();
      gate.resolve(); await rejection; assertEquals(await snapshot(), before);
    } finally { Bip39.sha256 = original; gate.resolve(); }
  });
  it('leaving the page while recovery waits for storage prevents credential writes', async () => {
    await setup(true); const gate = deferred(); let current = true;
    const lease = cfg.withAccountStorage(cfg.getAccountRevision(), () => gate.promise);
    const before = await snapshot();
    const pending = cfg.recover(vector.entropy, () => current);
    const rejection = assertRejects(() => pending);
    current = false; gate.resolve(); await lease; await rejection;
    assertEquals(await snapshot(), before);
  });
  it('logout admission blocks recovery, preserving existing session until logout is decided', async () => {
    await setup(true); const lease = cfg.beginLogout(); const before = await snapshot();
    try { await assertRejects(() => cfg.recover(vector.mnemonic)); assertEquals(await snapshot(), before); }
    finally { cfg.finishLogoutTransition(lease); }
  });
  it('initial sync network failure retains recovered credentials and later retry decrypts test entity', async () => {
    const f = await setup(); await cfg.recover(vector.mnemonic);
    setHttpHandler(() => { throw new Error('synthetic network unavailable'); });
    assertEquals(await AuthenticatorService.instance.onlineSync(), false);
    assertBytes(cfg.getKey(), f.master); assert(cfg.hasConfiguredAccount());
    const authKey = bytes(32, 11), nonce = bytes(24, 12);
    const push = sodium.crypto_secretstream_xchacha20poly1305_init_push(authKey);
    const plaintext = '"otpauth://totp/Test:synthetic?secret=JBSWY3DPEHPK3PXP&issuer=Test"';
    const ct = sodium.crypto_secretstream_xchacha20poly1305_push(push.state, plaintext, null,
      sodium.crypto_secretstream_xchacha20poly1305_TAG_FINAL);
    setHttpHandler(req => {
      if (req.url.includes('/authenticator/key')) return {responseCode:200,result:JSON.stringify({
        encryptedKey:b64(sodium.crypto_secretbox_easy(authKey, nonce, f.master)),header:b64(nonce)})};
      if (req.url.includes('/authenticator/entity/diff')) return {responseCode:200,result:JSON.stringify({diff:[{
        id:'synthetic',encryptedData:b64(ct),header:b64(push.header),isDeleted:false,createdAt:1,updatedAt:1}]})};
      throw new Error('Unexpected fixture endpoint');
    });
    assertEquals(await AuthenticatorService.instance.onlineSync(), true);
    const entities = await AuthenticatorService.instance.getEntities(AccountMode.online);
    assertEquals(entities.length, 1); assertEquals(entities[0].rawData, plaintext);
  });
});

describe('Recovery UI STRUCTURAL CHECKS (not ArkUI execution or device evidence)', () => {
  const source = readFileSync(new URL('../../../entry/src/main/ets/pages/OnboardingFlow.ets', import.meta.url), 'utf8');
  const page = source.slice(source.indexOf('export struct RecoverAccountPage'), source.indexOf('/** SRP password login page. */'));
  it('STRUCTURAL CHECK: sensitive input cleared before await and lifetime is passed to service', () => {
    assert(page.indexOf("this.recoveryKey = '';", page.indexOf('const input:')) < page.indexOf('await Configuration.instance.recover'));
    assert(page.includes('recover(input, () => this.appearance === appearance)'));
    assert(page.includes('aboutToDisappear(): void {\n    this.appearance++;'));
    assert(page.includes('Configuration.instance.assertRevision(revision)'));
    assert(!page.includes('(e as Error).message'));
  });
  it('STRUCTURAL CHECK: successful generation handoff clears mnemonic; late callbacks guarded', () => {
    const generation = source.slice(source.indexOf('export struct RecoveryKeyPage'), source.indexOf('export struct PasswordReentryPage'));
    assert(generation.includes('appearance !== this.appearance'));
    assert(generation.includes("this.mnemonic = '';"));
    assert(generation.includes('this.result = undefined;'));
  });
});

describe('Recovery reset gate and session token storage upgrade', () => {
  it('requires password reset across restart and only clears after password attributes commit', async () => {
    const fixture = await setup();
    await cfg.recover(vector.mnemonic);
    assert(cfg.needsPasswordReset());
    await cfg.init();
    assert(cfg.needsPasswordReset());
    assertEquals(await Preferences.getString('token'), undefined);
    await assertRejects(() => cfg.completePasswordUpdate(cfg.getAccountRevision() - 1, fixture.attrs));
    assert(cfg.needsPasswordReset());
    await cfg.completePasswordUpdate(cfg.getAccountRevision(), fixture.attrs);
    await cfg.init();
    assert(!cfg.needsPasswordReset()); assert(cfg.hasConfiguredAccount());
  });

  it('migrates a legacy token and gives the secure copy precedence on retry', async () => {
    await setup();
    await Preferences.setString('token', 'synthetic-legacy');
    await cfg.init();
    assertEquals(cfg.getToken(), 'synthetic-legacy');
    assertEquals(await Preferences.getString('token'), undefined);
    await Preferences.setString('token', 'synthetic-stale-copy');
    await cfg.init();
    assertEquals(cfg.getToken(), 'synthetic-legacy');
    assertEquals(await Preferences.getString('token'), undefined);
  });
});

const { createHash, getDiffieHellman } = await import('node:crypto');
const { UserService } = await import('../gen/entry/src/main/ets/account/UserService.ts');
const { CryptoUtil } = await import('../gen/entry/src/main/ets/crypto/CryptoUtil.ts');
const { AccountSettingsService } = await import('../gen/entry/src/main/ets/account/AccountSettingsService.ts');

// The server side of Ente's go-srp exchange. Use Node's MODP16 parameter
// and SHA256 independently of the ArkTS SRP code used by the client.
function fixtureSrpServer(corruptProof) {
  const hash = (...parts) => createHash('sha256').update(Buffer.concat(parts)).digest();
  const integer = bytes => BigInt('0x' + bytes.toString('hex'));
  const pad = n => Buffer.from(n.toString(16).padStart(1024, '0'), 'hex');
  const N = integer(getDiffieHellman('modp16').getPrime()), g = 5n, b = 45233157n;
  const pow = (value, exponent) => {
    let result = 1n;
    while (exponent) {
      if (exponent & 1n) result = result * value % N;
      value = value * value % N; exponent >>= 1n;
    }
    return result;
  };
  let M1, M2;
  return req => {
    const body = JSON.parse(req.extraData);
    if (req.url.endsWith('/users/srp/setup')) {
      const A = Buffer.from(body.srpA,'base64'), v = integer(Buffer.from(body.srpVerifier,'base64'));
      const B = pad((integer(hash(pad(N),pad(g))) * v + pow(g,b)) % N);
      const S = pad(pow(integer(A) * pow(v,integer(hash(A,B))) % N,b));
      M1 = hash(A,B,S); M2 = hash(A,M1,hash(S));
      return { responseCode:200, result:JSON.stringify({ setupID:'synthetic-setup', srpB:b64(B) }) };
    }
    assert(req.url.endsWith('/users/srp/update'));
    assertEquals(body.srpM1,b64(M1)); assertEquals(body.setupID,'synthetic-setup');
    assertEquals(body.logOutOtherDevices,true);
    if (corruptProof) M2[0] ^= 1;
    return { responseCode:200, result:JSON.stringify({ setupID:body.setupID, srpM2:b64(M2) }) };
  };
}

describe('Password updates with an independent Ente SRP server', () => {
  for (const corrupt of [true,false]) {
    it(corrupt ? 'rejects an incorrect server proof and preserves the recovery gate' :
      'verifies server proof, retains the master key and can reauthenticate with the new password', async () => {
      const f = await setup(); await cfg.recover(vector.mnemonic);
      const original = CryptoUtil.deriveSensitiveKey;
      // Exercise genuine Argon2id at fixture cost, including verification of the saved parameters.
      CryptoUtil.deriveSensitiveKey = async (password,salt) => ({
        key:await CryptoUtil.deriveKey(password,salt,65536,2), memLimit:65536, opsLimit:2
      });
      try {
        setHttpHandler(fixtureSrpServer(corrupt));
        const update = () => UserService.changePassword('example-synthetic',true);
        if (corrupt) {
          const before = cfg.getKeyAttributes().toJson();
          await assertRejects(update); assert(cfg.needsPasswordReset());
          assertEquals(cfg.getKeyAttributes().toJson(),before);
        } else {
          await update(); await cfg.init();
          assert(!cfg.needsPasswordReset()); assertBytes(cfg.getKey(),f.master);
          await cfg.verifyCurrentPassword('example-synthetic');
          const sent = requestLog.length;
          await assertRejects(() => UserService.changePassword('another-example',true,'incorrect'));
          assertEquals(requestLog.length,sent);
        }
      } finally { CryptoUtil.deriveSensitiveKey = original; }
    });
  }
});

describe('Account security endpoints with synthetic sessions', () => {
  const ok = body => ({responseCode:200,result:JSON.stringify(body)});
  it('never revokes the current session and binds other-session revocation to the verified account',async()=>{
    await setup(true); const service = new AccountSettingsService();
    setHttpHandler(req => req.method === 'GET' ? ok({sessions:[{token:cfg.getToken()},{token:'other/test'}]}) : ok({}));
    const sessions = await service.sessions(); await assertRejects(()=>service.revoke(sessions[0]));
    assertEquals(requestLog.length,1); await service.revoke(sessions[1]);
    assert(requestLog.at(-1).url.endsWith('token=other%2Ftest'));
    await cfg.setUserId(98); await assertRejects(()=>service.sessions()); assertEquals(requestLog.length,2);
  });
  it('requires server approval to disable email verification and validates passkey management responses',async()=>{
    await setup(true); const service = new AccountSettingsService();
    setHttpHandler(()=>ok({profileData:{canDisableEmailMFA:false,isEmailMFAEnabled:true}}));
    await assertRejects(()=>service.changeEmailMfa(false));
    assertEquals(requestLog.length,1);
    setHttpHandler(req=>req.url.endsWith('/recovery-status') ? ok({isPasskeyRecoveryEnabled:true}) :
      ok({accountsUrl:'https://accounts.ente.io',accountsToken:'sample/token'}));
    assertEquals(await service.passkeyManagementLink(),'https://accounts.ente.io/passkeys?token=sample%2Ftoken');
  });
  it('rejects damaged deletion challenge before the deletion request or local cleanup',async()=>{
    await setup(true); const service = new AccountSettingsService();
    setHttpHandler(()=>ok({encryptedChallenge:b64(bytes(80,0))}));
    await assertRejects(()=>service.deleteAccount('not_listed','')); assertEquals(requestLog.length,1);
    assertEquals(requestLog[0].method,'GET'); assert(cfg.hasConfiguredAccount());
  });
  it('passkey polling uses an unauthenticated request and rejects results after a session transition',async()=>{
    await setup(true); const rev=cfg.getAccountRevision();
    setHttpHandler(()=>({responseCode:400,result:'{}'}));
    assertEquals(await UserService.pollPasskey('pending/test',rev),undefined);
    assert(!requestLog[0].header['X-Auth-Token']); assert(requestLog[0].url.endsWith('pending%2Ftest'));
    setHttpHandler(async()=>{await cfg.setUserId(99);return ok({});});
    await assertRejects(()=>UserService.pollPasskey('stale',rev));
  });
});

describe('Self-hosted endpoint and staged credentials', () => {
  it('prevents an endpoint switch while an encrypted login response or token is staged', async () => {
    await setup();
    const custom = 'https://self-hosted.example.test';
    const endpoint = cfg.getHttpEndpoint();
    await assertRejects(() => cfg.setEndpoint(custom));
    await cfg.setEncryptedToken(undefined);
    await cfg.setToken('synthetic-partial');
    await assertRejects(() => cfg.setEndpoint(custom));
    assertEquals(cfg.getHttpEndpoint(),endpoint);
  });
});
