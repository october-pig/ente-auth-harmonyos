import { Code } from '../models/Code';
import { OtpType } from '../otp/OtpTypes';
import { Base32 } from '../otp/Base32';

export class WatchOmission {
  label: string;
  counter: boolean;
  constructor(label: string, counter: boolean) {
    this.label = label;
    this.counter = counter;
  }
}

export class WatchSummary {
  compatible: number = 0;
  omitted: WatchOmission[] = [];
}

// A local compatibility check, independent of device discovery. No keys or codes
// are returned to the settings component or to Wear Engine.
function supported(code: Code): boolean {
  if (code.type === OtpType.hotp) { return false; }
  if (code.type === OtpType.totp && (!Number.isInteger(code.period) || code.period < 1 ||
    !Number.isInteger(code.digits) || code.digits < 1 || code.digits > 10)) { return false; }
  const secret = code.secret.toUpperCase().trim().replaceAll(' ', '').replace(/=+$/, '');
  if (!/^[A-Z2-7]+$/.test(secret)) { return false; }
  // The upstream watch bridge accepts this legacy mobile case.
  if (secret.length === 1) { return true; }
  try {
    const bytes = Base32.decode(secret);
    bytes.fill(0);
    return bytes.length > 0;
  } catch (_error) { return false; }
}

export function inspectWatchCodes(codes: Code[]): WatchSummary {
  const result = new WatchSummary();
  for (const code of codes) {
    if (code.hasError) { result.omitted.push(new WatchOmission('', false)); continue; }
    if (code.isTrashed) { continue; }
    if (supported(code)) { result.compatible++; }
    else { result.omitted.push(new WatchOmission(code.issuer ? code.issuerAccount : code.account, code.type === OtpType.hotp)); }
  }
  return result;
}
