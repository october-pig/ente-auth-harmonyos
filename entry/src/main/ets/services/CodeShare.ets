import { Code } from '../models/Code';
import { CryptoUtil } from '../crypto/CryptoUtil';
import { OtpTypeUtil } from '../otp/OtpTypes';
import { generateFutureTotpCodes } from '../otp/TotpUtil';

interface SharedCodes {
  startTime: number;
  step: number;
  codes: string;
}

function encode(bytes: Uint8Array): string {
  return CryptoUtil.bin2base64(bytes, true).replace(/=+$/, '');
}

export async function createCodeShareLink(code: Code, minutes: number): Promise<string> {
  if (!OtpTypeUtil.canShareCodes(code.type) || ![2, 5, 10].includes(minutes) ||
    !Number.isSafeInteger(code.period) || code.period <= 0) {
    throw new Error('Unsupported share parameters');
  }
  const result = await generateFutureTotpCodes(code, Math.ceil(minutes * 60 / code.period));
  const payload: SharedCodes = { startTime: result[0], step: code.period, codes: result[1].join(',') };
  const bytes = CryptoUtil.utf8Encode(JSON.stringify(payload));
  const key = CryptoUtil.generateKey();
  try {
    const encrypted = await CryptoUtil.encryptData(bytes, key);
    if (encrypted.encryptedData === undefined || encrypted.header === undefined) {
      throw new Error('Share encryption failed');
    }
    return `https://auth.ente.com/share?data=${encode(encrypted.encryptedData)}&header=${encode(encrypted.header)}#${encode(key)}`;
  } finally {
    bytes.fill(0);
    key.fill(0);
  }
}
