import { CryptoUtil } from '../crypto/CryptoUtil';
import { Bip39 } from './Bip39';
import { UriComponent, Utf8Strict } from '../models/UriComponent';
import { Configuration } from './Configuration';
import { HttpClient, HttpSession, HttpResult } from '../network/HttpClient';

export function accountsPage(origin: string | undefined, page: string): string {
  if (!origin || !/^https:\/\/[a-z0-9.\-\[\]:]+\/?$/i.test(origin)) { throw new Error('Invalid accounts origin'); }
  return origin.replace(/\/$/, '') + page;
}

export interface ActiveSession {
  token: string;
  prettyUA: string;
  ip: string;
  isCurrent?: boolean;
}

export interface EmailMfa {
  canDisableEmailMFA: boolean;
  isEmailMFAEnabled: boolean;
}

/** Bind the settings page to the account that passed local reauthentication. */
export class AccountSettingsService {
  private config: Configuration = Configuration.instance;
  private revision: number = this.config.getAccountRevision();
  private session: HttpSession = new HttpSession(this.config.getHttpEndpoint(), this.config.getToken());

  assertCurrent(): void {
    this.config.assertAccountWork(this.revision);
    if (!this.session.token || !this.config.hasConfiguredAccount()) { throw new Error('Account required'); }
  }

  private checked(result: HttpResult): Record<string, Object> {
    this.assertCurrent();
    if (result.statusCode < 200 || result.statusCode >= 300) { throw new Error('Account request failed'); }
    return result.body as Record<string, Object>;
  }

  async requestEmailCode(email: string): Promise<void> {
    this.assertCurrent();
    const body: Record<string, Object> = { 'email': email, 'purpose': 'change', 'mobile': true };
    this.checked(await HttpClient.post('/users/ott', body, this.session));
  }

  async changeEmail(email: string, ott: string): Promise<void> {
    this.assertCurrent();
    const body: Record<string, Object> = { 'email': email, 'ott': ott };
    this.checked(await HttpClient.post('/users/change-email', body, this.session));
    await this.config.acceptVerifiedEmail(email, this.revision);
  }

  async passkeyManagementLink(): Promise<string> {
    this.assertCurrent();
    const status = this.checked(await HttpClient.get('/users/two-factor/recovery-status', this.session));
    if (typeof status['isPasskeyRecoveryEnabled'] !== 'boolean') { throw new Error('Invalid recovery status'); }
    if (status['isPasskeyRecoveryEnabled'] === false) {
      const phrase = await this.config.getRecoveryMnemonic();
      const recovery = CryptoUtil.hex2bin(await Bip39.mnemonicToEntropy(phrase));
      const secret = CryptoUtil.generateKey();
      try {
        const encrypted = CryptoUtil.encryptSync(secret, recovery);
        const body: Record<string, Object> = { 'secret': CryptoUtil.bin2base64(secret),
          'userSecretCipher': CryptoUtil.bin2base64(encrypted.encryptedData as Uint8Array),
          'userSecretNonce': CryptoUtil.bin2base64(encrypted.nonce as Uint8Array) };
        this.assertCurrent();
        this.checked(await HttpClient.post('/users/two-factor/passkeys/configure-recovery', body, this.session));
      } finally { secret.fill(0); recovery.fill(0); }
    }
    const result = this.checked(await HttpClient.get('/users/accounts-token', this.session));
    const token = result['accountsToken'];
    if (typeof token !== 'string' || !token) { throw new Error('Missing accounts token'); }
    return accountsPage(result['accountsUrl'] as string, '/passkeys') + '?token=' + encodeURIComponent(token);
  }

  async deletionSummary(): Promise<number[] | undefined> {
    this.assertCurrent();
    const result = await HttpClient.get('/users/deletion-summary', this.session);
    this.assertCurrent();
    if (result.statusCode === 404) { return undefined; }
    const data = this.checked(result);
    const counts = [data['photosAndVideosCount'], data['authenticatorCodesCount'], data['lockerRecordsCount']] as number[];
    if (!counts.every((n: number) => Number.isSafeInteger(n) && n >= 0)) { throw new Error('Invalid deletion summary'); }
    return counts;
  }

  async deleteAccount(reason: string, feedback: string): Promise<void> {
    this.assertCurrent();
    if (!['missing_feature', 'unexpected_behaviour', 'found_another_service', 'not_listed'].includes(reason)) {
      throw new Error('Deletion reason required');
    }
    const attrs = this.config.getKeyAttributes();
    const secret = this.config.getSecretKey();
    if (!attrs || !secret) { throw new Error('Missing account keys'); }
    const result = this.checked(await HttpClient.get('/users/delete-challenge', this.session));
    const bytes = CryptoUtil.openSealSync(CryptoUtil.base642bin(result['encryptedChallenge'] as string),
      CryptoUtil.base642bin(attrs.publicKey), secret);
    let challenge: string;
    try { challenge = Utf8Strict.decode(Array.from(bytes)); } finally { bytes.fill(0); }
    const host = UriComponent.parse(this.session.endpoint).host.split(':')[0];
    if (challenge.startsWith('delete-jwt')) { challenge = challenge.slice(10); }
    else if (['api.ente.com', 'api.ente.in', 'localhost'].includes(host)) { throw new Error('Invalid deletion challenge'); }
    if (!challenge) { throw new Error('Missing deletion challenge'); }
    const body: Record<string, Object> = { 'challenge': challenge, 'reasonCategory': reason };
    if (feedback.trim()) { body['feedback'] = feedback.trim(); }
    let lease = this.config.beginLogout();
    try {
      lease = await this.config.prepareLogout(lease);
      const response = await HttpClient.delete('/users/delete', this.session, body);
      if (response.statusCode < 200 || response.statusCode >= 300) { throw new Error('Account deletion failed'); }
      await this.config.logout(lease);
    } finally { this.config.finishLogoutTransition(lease); }
  }

  async sessions(): Promise<ActiveSession[]> {
    this.assertCurrent();
    const result = this.checked(await HttpClient.get('/users/sessions', this.session));
    if (!Array.isArray(result['sessions'])) { throw new Error('Invalid session list'); }
    const sessions = result['sessions'] as ActiveSession[];
    if (!sessions.every((item: ActiveSession) => !!item && typeof item.token === 'string' && !!item.token)) {
      throw new Error('Invalid session');
    }
    return sessions;
  }

  isCurrent(item: ActiveSession): boolean {
    return item.isCurrent === true || item.token === this.session.token;
  }

  async revoke(item: ActiveSession): Promise<void> {
    this.assertCurrent();
    if (this.isCurrent(item)) { throw new Error('Current session'); }
    this.checked(await HttpClient.delete('/users/session?token=' + encodeURIComponent(item.token), this.session));
  }

  async emailMfa(): Promise<EmailMfa> {
    this.assertCurrent();
    const result = this.checked(await HttpClient.get('/users/details/v2?memoryCount=false', this.session));
    const profile = result['profileData'] as EmailMfa;
    if (!profile || typeof profile.isEmailMFAEnabled !== 'boolean' || typeof profile.canDisableEmailMFA !== 'boolean') {
      throw new Error('Invalid profile');
    }
    return profile;
  }

  async changeEmailMfa(enable: boolean): Promise<void> {
    const profile = await this.emailMfa();
    if (!enable && !profile.canDisableEmailMFA) { throw new Error('SRP update required'); }
    this.assertCurrent();
    const body: Record<string, Object> = { 'isEnabled': enable };
    this.checked(await HttpClient.put('/users/email-mfa', body, this.session));
  }
}
