import { url } from '@kit.ArkTS';

const RESERVED: string[] = ['local', 'localhost', 'internal', 'arpa', 'lan', 'home', 'corp', 'intranet',
  'invalid', 'test', 'localdomain', 'onion'];

/** Wire metadata is a list of plain domain names. Never interpret it as a URL or a destination. */
export function savedHost(raw: string): string {
  const host = raw.trim().toLowerCase().replace(/\.$/, '');
  if (!host || host.length > 253) { return ''; }
  const labels = host.split('.');
  const tld = labels[labels.length - 1];
  if (labels.length < 2 || tld.length < 2 || /^[0-9]+$/.test(tld) || RESERVED.includes(tld)) { return ''; }
  for (const label of labels) {
    if (!label || label.length > 63 || !/^[a-z0-9-]+$/.test(label) ||
      label.startsWith('-') || label.endsWith('-')) { return ''; }
  }
  return host;
}

export function normalizeWebsites(sites: string[]): string[] {
  if (!Array.isArray(sites)) { return []; }
  const hosts = new Set<string>();
  for (const site of sites) {
    if (typeof site !== 'string') { continue; }
    const name = savedHost(site);
    if (name) { hosts.add(name); }
  }
  return Array.from(hosts);
}

/** Only user-entered values can include a scheme or path. Discard both before saving. */
export function websiteHost(input: string): string {
  const raw = input.trim();
  if (!raw || /[\s@\\]/.test(raw) || raw.length > 2048) { return ''; }
  const text = raw.replace(/^https?:\/\//i, '');
  const authority = text.split(/[/?#]/)[0];
  if (!authority || /[%:\[\]]/.test(authority)) { return ''; }
  try {
    const site = new url.URL('https://' + authority);
    return savedHost(site.hostname);
  } catch (_error) { return ''; }
}
