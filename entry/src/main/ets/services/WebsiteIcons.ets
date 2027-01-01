import { http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { savedHost } from '../models/Websites';
import { Preferences } from '../storage/Preferences';

const LIMIT: number = 256 * 1024;
const ENABLED: string = 'should_fetch_remote_icons';
const TYPES: string[] = ['image/png', 'image/webp', 'image/jpeg', 'image/gif'];

/** Only explicitly chosen icon domains go to Ente's public icon service.
 * Never use the account client here. Decoded images have a process-only cache.
 */
export class WebsiteIcons {
  private static allowed: boolean = false;
  private static epoch: number = 0;
  private static pending: Map<string, Promise<string>> = new Map<string, Promise<string>>();
  private static requests: Set<http.HttpRequest> = new Set<http.HttpRequest>();
  private static images: Map<string, string> = new Map<string, string>();

  static async init(): Promise<void> {
    WebsiteIcons.clear();
    const epoch = WebsiteIcons.epoch;
    const enabled = await Preferences.getBool(ENABLED);
    if (epoch === WebsiteIcons.epoch) { WebsiteIcons.allowed = enabled; }
  }

  static enabled(): boolean { return WebsiteIcons.allowed; }

  static async setEnabled(enabled: boolean): Promise<void> {
    if (!enabled) { WebsiteIcons.clear(); }
    const epoch = WebsiteIcons.epoch;
    await Preferences.setBool(ENABLED, enabled);
    if (epoch === WebsiteIcons.epoch) { WebsiteIcons.allowed = enabled; }
  }

  static clear(): void {
    WebsiteIcons.allowed = false;
    WebsiteIcons.epoch++;
    WebsiteIcons.images.clear();
    WebsiteIcons.pending.clear();
    for (const req of WebsiteIcons.requests) {
      try { req.destroy(); } catch (_error) { /* Already closed. Continue cancelling other requests. */ }
    }
    WebsiteIcons.requests.clear();
  }

  static async load(domain: string): Promise<string> {
    if (!WebsiteIcons.allowed || typeof domain !== 'string') { return ''; }
    const host = savedHost(domain);
    if (!host) { return ''; }
    const cached = WebsiteIcons.images.get(host);
    if (cached) { return cached; }
    const pending = WebsiteIcons.pending.get(host);
    if (pending) { return pending; }
    const epoch = WebsiteIcons.epoch;
    // All callers, including those joining a pending job, must observe opt-out
    // even if the native image decoder was still releasing its resources.
    const job = WebsiteIcons.fetchIcon(host, epoch)
      .then((uri: string) => epoch === WebsiteIcons.epoch && WebsiteIcons.allowed ? uri : '')
      .catch(() => '');
    WebsiteIcons.pending.set(host, job);
    try { return await job; }
    finally {
      if (epoch === WebsiteIcons.epoch) { WebsiteIcons.pending.delete(host); }
    }
  }

  private static async fetchIcon(host: string, epoch: number): Promise<string> {
    const req = http.createHttp();
    WebsiteIcons.requests.add(req);
    try {
      const response = await req.request('https://icons.ente.com/v1/' + host, {
        method: http.RequestMethod.GET, expectDataType: http.HttpDataType.ARRAY_BUFFER,
        usingCache: false, maxRedirects: 0, maxLimit: LIMIT, connectTimeout: 5000, readTimeout: 7000
      });
      const data = response.result;
      if (epoch !== WebsiteIcons.epoch || response.responseCode !== 200 || !(data instanceof ArrayBuffer) ||
        data.byteLength === 0 || data.byteLength > LIMIT) { return ''; }
      const source = image.createImageSource(data);
      try {
        const info = await source.getImageInfo();
        if (epoch !== WebsiteIcons.epoch || !TYPES.includes(info.mimeType) || info.size.width < 1 ||
          info.size.height < 1 || info.size.width > 1024 || info.size.height > 1024) { return ''; }
        const uri = 'data:' + info.mimeType + ';base64,' + new util.Base64Helper().encodeToStringSync(new Uint8Array(data));
        const headers = response.header as Record<string, string>;
        if (!/no-store/i.test(headers['cache-control'] ?? headers['Cache-Control'] ?? '')) {
          if (WebsiteIcons.images.size >= 32) { WebsiteIcons.images.delete(Array.from(WebsiteIcons.images.keys())[0]); }
          WebsiteIcons.images.set(host, uri);
        }
        return uri;
      } finally { await source.release(); }
    } catch (_error) { return ''; }
    finally { if (WebsiteIcons.requests.delete(req)) { req.destroy(); } }
  }
}
