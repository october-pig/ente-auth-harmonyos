/**
 * DesignTokens — unified visual scale for Ente Auth for HarmonyOS.
 *
 * Pure ArkTS constants (no ArkUI decorators) so every page, component, and
 * host-side check shares one disciplined spacing, radius, and type rhythm.
 */
export class Space {
  static readonly xxs: number = 4;
  static readonly xs: number = 8;
  static readonly sm: number = 12;
  static readonly md: number = 16;
  static readonly lg: number = 20;
  static readonly xl: number = 24;
  static readonly xxl: number = 32;
}

export class Radius {
  static readonly xs: number = 8;
  static readonly sm: number = 10;
  static readonly control: number = 12;
  static readonly button: number = 14;
  static readonly banner: number = 14;
  static readonly group: number = 20;
  static readonly pill: number = 999;
}

export class TypeScale {
  static readonly hero: number = 28;
  static readonly pageTitle: number = 20;
  static readonly sectionTitle: number = 13;
  static readonly body: number = 16;
  static readonly subhead: number = 15;
  static readonly caption: number = 13;
  static readonly micro: number = 11;
  static readonly otp: number = 28;
  static readonly otpCompact: number = 23;
}

export class LayoutMetrics {
  static readonly pageGutter: number = 16;
  static readonly formMaxWidth: number = 560;
  static readonly listMaxWidth: number = 720;
  static readonly headerHeight: number = 56;
  static readonly buttonHeight: number = 48;
  static readonly inputHeight: number = 48;
  static readonly rowMinHeight: number = 54;
  static readonly iconHitTarget: number = 44;
  static readonly dividerStroke: number = 0.5;
}

export class Motion {
  static readonly quick: number = 160;
  static readonly standard: number = 220;
}

/** Single-letter monogram fallback when an issuer has no matching brand SVG. */
export function issuerMonogram(issuer: string, account: string = ''): string {
  const source: string = (issuer.trim() || account.trim()).replace(/^[^A-Za-z0-9\u4e00-\u9fff]+/, '');
  if (source.length === 0) {
    return '#';
  }
  return source.substring(0, 1).toUpperCase();
}
