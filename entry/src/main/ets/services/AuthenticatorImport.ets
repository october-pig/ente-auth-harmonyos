import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { Code } from '../models/Code';
import { CodeDisplay } from '../models/CodeDisplay';
import { Utf8Strict } from '../models/UriComponent';
import { archiveArray, archiveBytes, archiveMap, archiveText, unarchive } from './KeyedArchive';
import { Base32 } from '../otp/Base32';
import { Otp } from '../otp/Otp';
import { CryptoBridge } from '../crypto/CryptoBridge';
import { CryptoUtil } from '../crypto/CryptoUtil';
import { OtpType } from '../otp/OtpTypes';
import { ImportService } from './ImportService';

type Fields = Record<string, Object>;
export class ImportPasswordRequired extends Error {}

function rows(value: Object): Fields[] {
  if (!Array.isArray(value)) { throw new Error('Invalid export entries'); }
  return value as Fields[];
}

function text(value: Object, fallback: string = ''): string {
  if (value === undefined || value === null) { return fallback; }
  if (typeof value !== 'string') { throw new Error('Invalid text field'); }
  return value as string;
}

function numberField(value: Object, fallback: number): number {
  if (value === undefined || value === null) { return fallback; }
  const n = Number(value);
  if (!Number.isSafeInteger(n)) { throw new Error('Invalid numeric field'); }
  return n;
}

function codeFromFields(type: string, account: string, issuer: string, secret: string,
  algorithm: Object, digits: Object, period: Object, counter: Object, display: CodeDisplay): Code {
  const kind = type.toLowerCase();
  const width = numberField(digits, 6) || 6;
  if (!['totp', 'steam', 'hotp'].includes(kind) || width < 1 || width > 10 || !secret) {
    throw new Error('Invalid OTP entry');
  }
  const step = numberField(period, 30);
  const count = numberField(counter, 0);
  if (count < 0) { throw new Error('Invalid HOTP counter'); }
  const org = encodeURIComponent(issuer);
  const uri = `otpauth://${kind}/${org}:${encodeURIComponent(account)}?secret=${encodeURIComponent(secret)}` +
    `&issuer=${org}&algorithm=${encodeURIComponent(text(algorithm, 'SHA1'))}&digits=${width}` +
    (kind === 'hotp' ? `&counter=${count}` : `&period=${step > 0 ? step : 30}`);
  return Code.fromOTPAuthUrl(uri, display);
}

function groupNames(value: Object, key: string): Map<string, string> {
  const groups = new Map<string, string>();
  if (value) { for (const group of rows(value)) { groups.set(text(group[key]), text(group['name'])); } }
  return groups;
}

function decode(bytes: Uint8Array): string { return Utf8Strict.decode(Array.from(bytes)); }

function passwordBytes(password?: string): Uint8Array {
  if (password === undefined) { throw new ImportPasswordRequired(); }
  return CryptoUtil.utf8Encode(password);
}

async function pbkdf(password: Uint8Array, salt: Uint8Array, iterations: number, hash: string): Promise<Uint8Array> {
  if (iterations < 1 || iterations > 10000000) { throw new Error('Invalid iteration count'); }
  const spec: cryptoFramework.PBKDF2Spec = { algName: 'PBKDF2', password: password, salt: salt,
    iterations: iterations, keySize: 32 };
  return (await cryptoFramework.createKdf('PBKDF2|' + hash).generateSecret(spec)).data;
}

async function decrypt(key: Uint8Array, iv: Uint8Array, encrypted: Uint8Array,
  additional: string = ''): Promise<Uint8Array> {
  if (encrypted.length < 16) { throw new Error('Truncated encrypted export'); }
  const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
  const sym = await cryptoFramework.createSymKeyGenerator('AES256').convertKey({ data: key });
  try {
    const params: cryptoFramework.GcmParamsSpec = { algName: 'GcmParamsSpec', iv: { data: iv },
      aad: { data: CryptoUtil.utf8Encode(additional) }, authTag: { data: encrypted.slice(-16) } };
    await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, sym, params);
    return (await cipher.doFinal({ data: encrypted.subarray(0, encrypted.length - 16) })).data;
  } finally { sym.clearMem(); }
}

function withTag(bytes: Uint8Array, hex: string): Uint8Array {
  const tag = CryptoUtil.hex2bin(hex);
  if (tag.length !== 16) { throw new Error('Invalid tag'); }
  const result = new Uint8Array(bytes.length + tag.length);
  result.set(bytes); result.set(tag, bytes.length); return result;
}

async function aegisDB(data: Fields, password?: string): Promise<Fields> {
  const header = data['header'] as Fields;
  if (!header['slots']) { return data['db'] as Fields; }
  const pw = passwordBytes(password);
  let master: Uint8Array | undefined;
  try {
    for (const slot of rows(header['slots'])) {
      if (slot['type'] !== 1) { continue; }
      const spec: cryptoFramework.ScryptSpec = { algName: 'SCRYPT', passphrase: pw,
        salt: CryptoUtil.hex2bin(text(slot['salt'])), n: numberField(slot['n'], 0), r: numberField(slot['r'], 0),
        p: numberField(slot['p'], 0), keySize: 32, maxMemory: 256 * 1024 * 1024 };
      if (spec.n <= 1 || spec.r < 1 || spec.p < 1 || spec.n * spec.r * spec.p > 8388608) { throw new Error('Invalid scrypt cost'); }
      const key = (await cryptoFramework.createKdf('SCRYPT').generateSecret(spec)).data;
      const params = slot['key_params'] as Fields;
      try {
        master = await decrypt(key, CryptoUtil.hex2bin(text(params['nonce'])),
          withTag(CryptoUtil.hex2bin(text(slot['key'])), text(params['tag'])));
        break;
      } catch (_invalidSlot) { continue; } finally { key.fill(0); }
    }
    if (master === undefined) { throw new Error('Invalid backup password'); }
    const params = header['params'] as Fields;
    const bytes = await decrypt(master, CryptoUtil.hex2bin(text(params['nonce'])),
      withTag(CryptoUtil.base642bin(text(data['db'])), text(params['tag'])));
    try { return JSON.parse(decode(bytes)) as Fields; } finally { bytes.fill(0); }
  } finally { pw.fill(0); master?.fill(0); }
}

export class AuthenticatorImport {
  static async twoFas(content: string, password?: string): Promise<Code[]> {
    if (content.trimStart().startsWith('otpauth://')) { return ImportService.parsePlainText(content.trim()); }
    const data = JSON.parse(content) as Fields;
    if (data['schemaVersion'] !== 3 && data['schemaVersion'] !== 4) { throw new Error('Unsupported 2FAS version'); }
    const groups = groupNames(data['groups'], 'id');
    let entries = data['services'];
    if (data['reference'] !== undefined && data['reference'] !== null) {
      const fields = text(data['servicesEncrypted']).split(':');
      if (fields.length !== 3) { throw new Error('Invalid encrypted export'); }
      const pw = passwordBytes(password);
      let key: Uint8Array | undefined;
      try {
        key = await pbkdf(pw, CryptoUtil.base642bin(fields[1]), 10000, 'SHA256');
        const plain = await decrypt(key, CryptoUtil.base642bin(fields[2]), CryptoUtil.base642bin(fields[0]));
        try { entries = JSON.parse(decode(plain)) as Fields[]; } finally { plain.fill(0); }
      } finally { pw.fill(0); key?.fill(0); }
    }
    return rows(entries).map((entry: Fields) => {
      const otp = entry['otp'] as Fields;
      const tag = groups.get(text(entry['groupId']));
      return codeFromFields(text(otp['tokenType'], 'TOTP'), text(otp['account']), text(otp['issuer']) || text(entry['name']),
        text(entry['secret']), otp['algorithm'], otp['digits'], otp['period'], otp['counter'],
        new CodeDisplay(false, false, 0, 0, tag ? [tag] : []));
    });
  }

  static async aegis(content: string, password?: string): Promise<Code[]> {
    const db = await aegisDB(JSON.parse(content) as Fields, password);
    const groups = groupNames(db['groups'], 'uuid');
    return rows(db['entries']).map((item: Fields) => {
      const info = item['info'] as Fields;
      const tags: string[] = [];
      for (const id of (item['groups'] ?? []) as string[]) { const name = groups.get(id); if (name) { tags.push(name); } }
      return codeFromFields(text(item['type']), text(item['name']), text(item['issuer']), text(info['secret']),
        info['algo'], info['digits'], info['period'], info['counter'],
        new CodeDisplay(item['favorite'] === true, false, 0, 0, tags, text(item['note'])));
    });
  }

  static async andOtp(bytes: Uint8Array, password?: string): Promise<Code[]> {
    let entries: Fields[];
    try { entries = rows(JSON.parse(decode(bytes)) as Object); }
    catch (_notJson) {
      const pw = passwordBytes(password);
      let key: Uint8Array | undefined;
      try {
        if (bytes.length < 44) { throw new Error('Truncated andOTP backup'); }
        key = await pbkdf(pw, bytes.subarray(4, 16), new DataView(bytes.buffer, bytes.byteOffset, 4).getInt32(0), 'SHA1');
        const plain = await decrypt(key, bytes.subarray(16, 28), bytes.subarray(28));
        try { entries = rows(JSON.parse(decode(plain)) as Object); } finally { plain.fill(0); }
      } finally { pw.fill(0); key?.fill(0); }
    }
    return entries.filter((item: Fields) => ['totp', 'steam', 'hotp'].includes(text(item['type']).toLowerCase()))
      .map((item: Fields) => codeFromFields(text(item['type']), text(item['label']), text(item['issuer']), text(item['secret']),
        item['algorithm'], item['digits'], item['period'], item['counter'],
        new CodeDisplay(false, false, 0, 0, (item['tags'] ?? []) as string[])));
  }

  static async openAuthenticator(content: string, password?: string): Promise<Code[]> {
    const backup = JSON.parse(content) as Fields;
    const salt = CryptoUtil.base642bin(text(backup['salt']));
    const signature = CryptoUtil.base642bin(text(backup['passwordSignature']));
    const entries = rows(backup['totps']);
    if (salt.length !== 32 || signature.length !== 32) { throw new Error('Invalid Open Authenticator export'); }
    const pw = passwordBytes(password);
    let key: Uint8Array | undefined;
    try {
      key = CryptoBridge.openAuthenticatorKey(pw, salt);
      const actual = await Otp.hmacDigest('SHA256', key, pw);
      let difference = 0;
      for (let i = 0; i < 32; i++) { difference |= actual[i] ^ signature[i]; }
      if (difference !== 0) { throw new Error('Invalid backup password'); }
      const codes: Code[] = [];
      for (const entry of entries) {
        const account = entry['label'] ? await AuthenticatorImport.openField(entry['label'], key) : '';
        const issuer = entry['issuer'] ? await AuthenticatorImport.openField(entry['issuer'], key) : '';
        const secret = await AuthenticatorImport.openField(entry['secret'], key);
        const algo = text(entry['algorithm']).toLowerCase();
        const digits = numberField(entry['digits'], 6);
        if (digits < 1 || digits > 10) { throw new Error('Invalid OTP digits'); }
        codes.push(codeFromFields('totp', account || text(entry['uuid']), issuer, secret,
          ['sha1', 'sha256', 'sha512'].includes(algo) ? algo : 'sha1', digits, entry['validity'], 0, new CodeDisplay()));
      }
      return codes;
    } finally { pw.fill(0); key?.fill(0); }
  }

  private static async openField(value: Object, key: Uint8Array): Promise<string> {
    if (!Array.isArray(value)) { throw new Error('Expected encrypted field'); }
    const items = value as number[];
    if (items.length < 28 || !items.every((n: number) => Number.isInteger(n) && n >= 0 && n <= 255)) {
      throw new Error('Invalid encrypted field');
    }
    const bytes = Uint8Array.from(items);
    const plain = await decrypt(key, bytes.subarray(0, 12), bytes.subarray(12));
    try { return decode(plain); } finally { plain.fill(0); }
  }

  static async proton(content: string, password?: string): Promise<Code[]> {
    let data = JSON.parse(content) as Fields;
    if (data['version'] !== 1) { throw new Error('Unsupported Proton version'); }
    if (data['salt'] && data['content'] && !data['entries']) {
      const encrypted = CryptoUtil.base642bin(text(data['content']));
      const pw = passwordBytes(password);
      let key: Uint8Array | undefined;
      try {
        key = await CryptoUtil.deriveKey(pw, CryptoUtil.base642bin(text(data['salt'])), 19 * 1024 * 1024, 2);
        const plain = await decrypt(key, encrypted.subarray(0, 12), encrypted.subarray(12), 'proton.authenticator.export.v1');
        try { data = JSON.parse(decode(plain)) as Fields; } finally { plain.fill(0); }
      } finally { pw.fill(0); key?.fill(0); }
    }
    if (data['version'] !== 1) { throw new Error('Unsupported Proton payload'); }
    const codes: Code[] = [];
    for (const entry of rows(data['entries'])) {
      const item = entry['content'] as Fields;
      if (!item) { continue; }
      const uri = text(item['uri']);
      let code: Code;
      if (item['entry_type'] === 'Steam' && uri.startsWith('steam://')) {
        code = Code.fromAccountAndSecret(OtpType.steam, '', text(item['name']).trim() || 'Steam', uri.slice(8), undefined, 5);
      } else if (item['entry_type'] === 'Totp' && uri.startsWith('otpauth://')) {
        const parsed = Code.fromOTPAuthUrl(uri);
        code = codeFromFields('totp', parsed.account, parsed.issuer, parsed.secret, parsed.algorithm, parsed.digits,
          parsed.period, 0, new CodeDisplay());
      } else { continue; }
      code.display.note = text(entry['note']);
      codes.push(Code.fromOTPAuthUrl(JSON.parse(code.toOTPAuthUrlFormat()) as string));
    }
    return codes;
  }
}

async function digest(algorithm: string, bytes: Uint8Array): Promise<Uint8Array> {
  const md = cryptoFramework.createMd(algorithm);
  await md.update({ data: bytes });
  return (await md.digest()).data;
}

async function cbc(key: Uint8Array, iv: Uint8Array, encrypted: Uint8Array): Promise<Uint8Array> {
  const cipher = cryptoFramework.createCipher('AES256|CBC|PKCS7');
  const sym = await cryptoFramework.createSymKeyGenerator('AES256').convertKey({ data: key });
  try {
    const params: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: { data: iv } };
    await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, sym, params);
    return (await cipher.doFinal({ data: encrypted })).data;
  } finally { sym.clearMem(); key.fill(0); }
}

async function rncCryptor(bytes: Uint8Array, pw: Uint8Array): Promise<Uint8Array> {
  if (bytes.length < 82 || bytes[0] !== 3 || bytes[1] !== 1) { throw new Error('Invalid RNCryptor header'); }
  const mac = await pbkdf(pw, bytes.subarray(10, 18), 10000, 'SHA1');
  try {
    const signature = await Otp.hmacDigest('SHA256', mac, bytes.subarray(0, bytes.length - 32));
    let mismatch = 0;
    for (let i = 0; i < 32; i++) { mismatch |= signature[i] ^ bytes[bytes.length - 32 + i]; }
    if (mismatch !== 0) { throw new Error('Invalid backup password'); }
  } finally { mac.fill(0); }
  const key = await pbkdf(pw, bytes.subarray(2, 10), 10000, 'SHA1');
  return cbc(key, bytes.subarray(18, 34), bytes.subarray(34, bytes.length - 32));
}

export async function importOtpAuth(bytes: Uint8Array, password?: string): Promise<Code[]> {
  if (!bytes.length || bytes.length > 10 * 1024 * 1024) { throw new Error('Invalid OTP Auth file size'); }
  let outer: Map<string, Object | null> | undefined;
  for (const magic of ['Authenticator', 'OTPAuth']) {
    try {
      const plain = await cbc(await digest('SHA256', CryptoUtil.utf8Encode(magic)), new Uint8Array(16), bytes);
      const result = unarchive(plain);
      if (result.has('WrappedData') || result.has('Data')) { outer = result; break; }
    } catch (_notFormat) { continue; }
  }
  if (!outer) { throw new Error('Invalid OTP Auth archive'); }
  const pw = passwordBytes(password);
  const backup = outer.has('WrappedData');
  const version = outer.get('Version');
  const data = archiveBytes(outer.get(backup ? 'WrappedData' : 'Data'));
  let plain: Uint8Array;
  try {
    if ((backup && version === 1) || (!backup && version === 1.1)) {
      const iv = backup ? CryptoUtil.utf8Encode(archiveText(outer.get('IV'))) : archiveBytes(outer.get('IV'));
      const key = await digest('SHA256', CryptoUtil.utf8Encode(archiveText(outer.get('Salt')) + '-' + password));
      plain = await cbc(key, (await digest('SHA1', iv)).subarray(0, 16), data);
    } else if ((backup && version === 1.1) || (!backup && version === 1.2)) {
      plain = await rncCryptor(data, pw);
    } else { throw new Error('Unsupported OTP Auth version'); }
  } finally { pw.fill(0); }
  try {
    const root = unarchive(plain);
    let entries: Array<Object | null> = [];
    if (backup) {
      for (const folder of archiveArray(root.get('Folders'))) {
        const accounts = archiveMap(folder).get('accounts');
        if (accounts) { entries = entries.concat(archiveArray(accounts)); }
      }
    } else { entries.push(root); }
    return entries.map((value: Object | null) => {
      const item = archiveMap(value);
      const algo = item.get('algorithm') as number;
      const type = item.get('type');
      if (![1, 2].includes(type as number) || ![0, 1, 2, 3].includes(algo)) { throw new Error('Invalid OTP Auth entry'); }
      return codeFromFields(type === 1 ? 'hotp' : 'totp', archiveText(item.get('label')), archiveText(item.get('issuer') ?? ''),
        Base32.encode(archiveBytes(item.get('secret'))).replace(/=+$/, ''), ['SHA1','SHA1','SHA256','SHA512'][algo],
        item.get('digits') ?? 6, item.get('period') ?? 30, item.get('counter') ?? 0, new CodeDisplay());
    });
  } finally { plain.fill(0); }
}
