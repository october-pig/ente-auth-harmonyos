import { assert, assertEquals, assertRejects, describe, it } from '../framework.mjs';
import { readFileSync } from 'node:fs';
import { CodeDisplay } from '../gen/entry/src/main/ets/models/CodeDisplay.ts';
import { Code } from '../gen/entry/src/main/ets/models/Code.ts';
const read = name => readFileSync(new URL('../../../' + name, import.meta.url));
const domains = () => import('../gen/entry/src/main/ets/models/Websites.ts');
describe('Launcher icon package', () => {
  it('packages each advertised icon and retains the default', () => {
    const { app } = JSON.parse(read('AppScope/app.json5'));
    assertEquals(app.icon, '$media:ente_auth');
    assertEquals(app.alternateIcons.map(i => i.name), ['modern','light','dark','shield']);
    for (const icon of app.alternateIcons) {
      const bytes = read('AppScope/resources/base/media/' + icon.icon.slice(7) + '.png');
      assertEquals(bytes.readUInt32BE(0), 0x89504e47);
      assertEquals(bytes.readUInt32BE(16), bytes.readUInt32BE(20));
    }
  });
});
describe('Website associations in encrypted code metadata', () => {
  it('retains websites and the explicitly chosen website icon through edit and URL round trip', () => {
    const code = Code.fromOTPAuthUrl('otpauth://totp/demo?secret=JBSWY3DPEHPK3PXP');
    code.display = CodeDisplay.fromJsonObject({ websites: ['EXAMPLE.COM.', 'example.com', null, 'login.example.org'],
      iconSrc: 'website', iconID: 'example.com' });
    const edited = code.display.copyWith(true);
    assertEquals(edited.websites, ['example.com', 'login.example.org']);
    assert(!edited.equals(edited.copyWith(undefined,undefined,undefined,undefined,undefined,undefined,undefined,undefined,undefined,[])));
    const imported = Code.fromOTPAuthUrl(JSON.parse(code.toOTPAuthUrlFormat()));
    assertEquals(imported.display.websites, edited.websites);
    assertEquals(imported.display.iconSrc, 'website');
    assertEquals(imported.display.iconID, 'example.com');
  });
  it('omits empty website lists and ignores malformed metadata without dropping the account', () => {
    for (const websites of [null,{},'abc', [12, 'https://bad.example', 'name@site.org']]) {
      const display = CodeDisplay.fromJsonObject({ websites, note: 'preserved' });
      assertEquals(display.websites, []);
      assert(!('websites' in display.toJsonObject()));
      assertEquals(display.note, 'preserved');
    }
  });
  it('normalizes only hosts, ignoring URL paths and rejecting local or ambiguous icon input', async () => {
    const { websiteHost } = await domains();
    assertEquals(websiteHost('https://GitHub.com/login?q=test'), 'github.com');
    assertEquals(websiteHost('Ente.io'), 'ente.io');
    for (const bad of ['http://u:pw@x.com','example.com:8080','ftp://test.org','192.0.2.2',
      'localhost','localhost.local','internal.lan','a..com','bad name.org','a.net\\other','example.org%2Fother',
      '127.1', 'otpauth://totp/user?secret=ABC','-bad.com','user@example.com','example.org.abc1234.123']) {
      assertEquals(websiteHost(bad), '', bad);
    }
  });
});

import { image } from '../shims/kit-image.mjs';
import { resetHttp, setHttpHandler, requestLog } from '../shims/kit-network.mjs';
import { __resetPreferences } from '../shims/kit-arkdata.mjs';
import { Preferences } from '../gen/entry/src/main/ets/storage/Preferences.ts';

async function iconsFixture(run) {
  const { WebsiteIcons } = await import('../gen/entry/src/main/ets/services/WebsiteIcons.ts');
  resetHttp(); __resetPreferences(); await Preferences.init({});
  WebsiteIcons.clear();
  const original = image.createImageSource;
  const bytes = Uint8Array.from(read('AppScope/resources/base/media/ente_auth.png')).buffer;
  const info = { mimeType: 'image/png', size: { width: 64, height: 64 } };
  // TEST MODEL ASSUMPTION: supply ImageKit metadata to isolate request policy from decoding.
  image.createImageSource = () => ({ async getImageInfo() { return info; }, async release() {} });
  setHttpHandler(async () => ({ responseCode: 200, result: bytes }));
  try { await run(WebsiteIcons, info, bytes); }
  finally { image.createImageSource = original; WebsiteIcons.clear(); resetHttp(); }
}

describe('Website icon opt-in', () => {
  it('makes no request until enabled and sends only the normalized domain without auth headers', async () => {
    await iconsFixture(async icons => {
      assertEquals(await icons.load('example.org'), '');
      await icons.setEnabled(true);
      for (const bad of ['a@b.com', 'https://example.org/secret', 'invalid', '../x.net']) {
        assertEquals(await icons.load(bad), '');
      }
      assertEquals(requestLog.length, 0);
      const [a,b] = await Promise.all([icons.load('Example.org'), icons.load('example.org')]);
      assert(a.startsWith('data:image/png;base64,') && a === b);
      assertEquals(await icons.load('example.org'), a);
      assertEquals(requestLog.length, 1);
      const req = requestLog[0];
      assertEquals(req.url, 'https://icons.ente.com/v1/example.org');
      assertEquals(req.header, {});
      assertEquals(req.usingCache, false);
      assertEquals(req.maxLimit, 256 * 1024);
      assertEquals(req.maxRedirects, 0);
      await icons.setEnabled(false);
      assertEquals(await icons.load('example.org'), '');
      await icons.setEnabled(true);
      await icons.load('example.org');
      assertEquals(requestLog.length, 2);
    });
  });
  it('honors no-store and reloads only the persisted opt-in after a restart', async () => {
    await iconsFixture(async (icons, info, bytes) => {
      await icons.setEnabled(true);
      icons.clear();
      assert(!icons.enabled());
      await icons.init();
      assert(icons.enabled());
      setHttpHandler(async () => ({ responseCode: 200, result: bytes, header: { 'Cache-Control': 'private, no-store' } }));
      for (let i = 0; i < 2; i++) assert((await icons.load('example.org')).startsWith('data:image/png'));
      assertEquals(requestLog.length, 2);
      await icons.setEnabled(false);
      await icons.init();
      assertEquals(await icons.load('example.org'), '');
      assertEquals(requestLog.length, 2);
    });
  });
  it('discards shared downloads if disabled while ImageKit is releasing the image', async () => {
    await iconsFixture(async icons => {
      await icons.setEnabled(true);
      let release;
      const create = image.createImageSource;
      image.createImageSource = () => ({ ...create(), release: () => new Promise(resolve => { release = resolve; }) });
      const downloads = [icons.load('example.org'), icons.load('example.org')];
      await new Promise(resolve => setImmediate(resolve));
      await icons.setEnabled(false);
      release();
      assertEquals(await Promise.all(downloads), ['', '']);
    });
  });
  it('discards late responses after opt-out and rejects invalid sizes and formats', async () => {
    await iconsFixture(async (icons, info, bytes) => {
      await icons.setEnabled(true);
      let release;
      setHttpHandler(() => new Promise(resolve => { release = resolve; }));
      const old = icons.load('example.org');
      await new Promise(resolve => setImmediate(resolve));
      await icons.setEnabled(false);
      release({ responseCode: 200, result: bytes });
      assertEquals(await old, '');
      await icons.setEnabled(true);
      setHttpHandler(async () => ({responseCode:200, result:bytes}));
      info.size.width = 1025;
      assertEquals(await icons.load('wide.example'), '');
      info.size.width = 32;
      info.mimeType = 'image/svg+xml';
      assertEquals(await icons.load('vector.example'), '');
      info.mimeType = 'image/png';
      setHttpHandler(async () => ({responseCode:200, result:new ArrayBuffer(262145)}));
      assertEquals(await icons.load('huge.example'), '');
      setHttpHandler(async () => ({responseCode:404, result:bytes}));
      assertEquals(await icons.load('absent.example'), '');
    });
  });
});

describe('Watch compatibility', () => {
  it('omits HOTP and broken records, ignores trash and handles single-character secrets', async () => {
    const { inspectWatchCodes } = await import('../gen/entry/src/main/ets/services/WatchCompatibility.ts');
    const make = () => Code.fromOTPAuthUrl('otpauth://totp/Demo:sample?secret=JBSWY3DPEHPK3PXP');
    const counter = Code.fromOTPAuthUrl('otpauth://hotp/Counter?secret=JBSWY3DPEHPK3PXP&counter=1');
    const single = make(); single.secret = 'A';
    const broken = make(); broken.secret = '?';
    const trashed = make(); trashed.display.trashed = true;
    const unreadable = Code.withError('unreadable', 'no raw data is shown');
    const summary = inspectWatchCodes([make(), single, counter, broken, trashed, unreadable]);
    assertEquals(summary.compatible, 2);
    assertEquals(summary.omitted.map(item => item.counter), [true, false, false]);
    assert(!JSON.stringify(summary).includes('JBSWY3DPEHPK3PXP'));
    assert(!JSON.stringify(summary).includes('no raw data is shown'));
  });
});
