import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { createCipheriv, createHmac, pbkdf2Sync, scryptSync, argon2Sync } from 'node:crypto';
import { assert, assertEquals, assertRejects, assertThrows, describe, it } from '../framework.mjs';
import { Code } from '../gen/entry/src/main/ets/models/Code.ts';
import { createCodeShareLink } from '../gen/entry/src/main/ets/services/CodeShare.ts';
import { GoogleMigrationTracker } from '../gen/entry/src/main/ets/services/GoogleAuthImport.ts';
import { AuthenticatorImport, importOtpAuth } from '../gen/entry/src/main/ets/services/AuthenticatorImport.ts';
const sodium = createRequire(import.meta.url)('libsodium-wrappers-sumo');
await sodium.ready;
const fixture = name => readFileSync(new URL('../fixtures/auth-v4.4.27/' + name, import.meta.url), 'utf8');
const secret = 'JBSWY3DPEHPK3PXP';
const example = Code.fromOTPAuthUrl('otpauth://totp/example:demo?secret=' + secret);
const b64 = b => Buffer.from(b).toString('base64');

describe('Official mobile shared-code wire format', () => {
  for (const minutes of [2, 5, 10]) {
    it(minutes + ' minute links decrypt with libsodium and contain only scheduled RFC 6238 codes', async () => {
      const url = new URL(await createCodeShareLink(example, minutes));
      assertEquals(url.origin + url.pathname, 'https://auth.ente.com/share');
      const state = sodium.crypto_secretstream_xchacha20poly1305_init_pull(
        Buffer.from(url.searchParams.get('header'), 'base64url'), Buffer.from(url.hash.slice(1), 'base64url'));
      const opened = sodium.crypto_secretstream_xchacha20poly1305_pull(state, Buffer.from(url.searchParams.get('data'), 'base64url'));
      const body = JSON.parse(Buffer.from(opened.message).toString());
      assertEquals(Object.keys(body).sort(), ['codes','startTime','step']);
      assertEquals(body.startTime % 30000, 0); assertEquals(body.step, 30);
      const expected = Array.from({length: minutes * 2}, (_, i) => {
        const count = Buffer.alloc(8); count.writeBigUInt64BE(BigInt(body.startTime / 30000 + i));
        const digest = createHmac('sha1', Buffer.from('48656c6c6f21deadbeef','hex')).update(count).digest();
        return String((digest.readUInt32BE(digest[19] & 15) & 0x7fffffff) % 1e6).padStart(6, '0');
      });
      assertEquals(body.codes.split(','), expected);
    });
  }
  it('rejects unsupported duration and counter-based codes', async () => {
    await assertRejects(() => createCodeShareLink(example, 3));
    await assertRejects(() => createCodeShareLink(Code.fromOTPAuthUrl('otpauth://hotp/test?secret='+secret+'&counter=2'), 5));
  });
});

describe('Google Authenticator multi-frame exports', () => {
  it('buffers out of order, ignores repeats, rejects other exports, releases in index order', () => {
    const tracker = new GoogleMigrationTracker();
    const frame = (id, index) => ({ batchId:id, batchSize:2, batchIndex:index, codes:[index] });
    assertEquals(tracker.add(frame(-21,1)), undefined);
    assertEquals(tracker.add(frame(-21,1)), undefined);
    assertEquals(tracker.received(), 1);
    assertThrows(() => tracker.add(frame(33,0)));
    assertThrows(() => tracker.add(frame(-21,2)));
    assertEquals(tracker.add(frame(-21,0)), [0,1]);
    assertEquals(tracker.received(), 0);
  });
});

function aes(key, iv, data) {
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  return Buffer.concat([cipher.update(data), cipher.final(), cipher.getAuthTag()]);
}

describe('Third-party authenticator backups', () => {
  for (const [name, count] of [['account-1.1.otpauth',1],['account-1.2.otpauth',1],['backup-1.0.otpauthdb',2],['backup-1.1.otpauthdb',2],['backup-shared.otpauthdb',6]]) {
    it('imports official OTP Auth fixture ' + name, async () => {
      const bytes = Buffer.from(fixture(name + '.b64'),'base64');
      const codes = await importOtpAuth(bytes, 'abc123');
      assertEquals(codes.length, count);
      if (count > 1) { assertEquals(codes[1].counter, 7); assertEquals(codes[0].account, 'alice@example.com'); }
      await assertRejects(() => importOtpAuth(bytes, 'incorrect'));
    });
  }
  it('matches the official plaintext and password-encrypted Proton fixtures', async () => {
    const a = await AuthenticatorImport.proton(fixture('proton_authenticator_backup.json'));
    const encrypted = fixture('proton_authenticator_backup_encrypted_1231246.json');
    const b = await AuthenticatorImport.proton(encrypted, '1231246');
    assertEquals(a.length, 4); assertEquals(b.map(x=>x.rawData), a.map(x=>x.rawData));
    await assertRejects(() => AuthenticatorImport.proton(encrypted, 'wrong'));
  });
  it('retains 2FAS group, issuer and HOTP counter in clear and encrypted exports', async () => {
    const services = [{name:'Bank',groupId:'g',secret,otp:{tokenType:'HOTP',account:'one',counter:7}}];
    const data = {schemaVersion:4,groups:[{id:'g',name:'Work'}],services};
    const salt = Buffer.alloc(16,1), iv=Buffer.alloc(12,2);
    const enc = aes(pbkdf2Sync('password',salt,10000,32,'sha256'),iv,Buffer.from(JSON.stringify(services)));
    for (const item of [data,{...data,services:[],reference:'present',servicesEncrypted:[enc,salt,iv].map(b64).join(':')}]) {
      const [c] = await AuthenticatorImport.twoFas(JSON.stringify(item),'password');
      assertEquals([c.issuer,c.counter,c.display.tags],['Bank',7,['Work']]);
    }
  });
  it('reads encrypted andOTP binary exports and authenticates the tag', async () => {
    const count=Buffer.alloc(4);count.writeUInt32BE(5000);
    const salt=Buffer.alloc(12,3),iv=Buffer.alloc(12,4);
    const items=[{type:'TOTP',issuer:'Bank',label:'A',secret,tags:['Tag']}];
    const bytes=Buffer.concat([count,salt,iv,aes(pbkdf2Sync('pw',salt,5000,32,'sha1'),iv,Buffer.from(JSON.stringify(items)))]);
    const [c]=await AuthenticatorImport.andOtp(bytes,'pw');
    assertEquals(c.display.tags,['Tag']);bytes[bytes.length-1]^=1;
    await assertRejects(()=>AuthenticatorImport.andOtp(bytes,'pw'));
  });
  it('reads both layers of an encrypted Aegis vault and carries group and note',async()=>{
    const salt=Buffer.alloc(32,1), master=Buffer.alloc(32,2), iv=Buffer.alloc(12,3), dbIv=Buffer.alloc(12,4);
    const wrap=aes(scryptSync('pw',salt,32,{N:16384,r:8,p:1}),iv,master);
    const db=aes(master,dbIv,Buffer.from(JSON.stringify({groups:[{uuid:'g',name:'Work'}],entries:[{type:'totp',issuer:'Bank',name:'A',groups:['g'],favorite:true,note:'test',info:{secret}}]})));
    const data={header:{slots:[{type:1,salt:salt.toString('hex'),n:16384,r:8,p:1,key_params:{nonce:iv.toString('hex'),tag:wrap.subarray(-16).toString('hex')},key:wrap.subarray(0,-16).toString('hex')}],params:{nonce:dbIv.toString('hex'),tag:db.subarray(-16).toString('hex')}},db:b64(db.subarray(0,-16))};
    const [c]=await AuthenticatorImport.aegis(JSON.stringify(data),'pw');assertEquals([c.note,c.isPinned,c.display.tags],['test',true,['Work']]);
    await assertRejects(()=>AuthenticatorImport.aegis(JSON.stringify(data),'wrong'));
  });
  it('Open Authenticator verifies the password signature before decrypting fields',async()=>{
    const salt=Buffer.alloc(32,11),key=argon2Sync('argon2id',{message:Buffer.from('pw'),nonce:salt,parallelism:8,memory:4096,passes:3,tagLength:32});
    const field=(s,k)=>{const iv=Buffer.alloc(12,k);return [...iv,...aes(key,iv,Buffer.from(s))];};
    const data={salt:b64(salt),passwordSignature:createHmac('sha256',key).update('pw').digest('base64'),totps:[{uuid:'id',secret:field(secret,1),issuer:field('Bank',2),label:field('demo',3)}]};
    const [c]=await AuthenticatorImport.openAuthenticator(JSON.stringify(data),'pw');assertEquals([c.account,c.issuer],['demo','Bank']);
    await assertRejects(()=>AuthenticatorImport.openAuthenticator(JSON.stringify(data),'wrong'));
  });
});
