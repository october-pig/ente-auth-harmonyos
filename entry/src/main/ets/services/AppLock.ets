import { BusinessError } from '@kit.BasicServicesKit';
import { userAuth } from '@kit.UserAuthenticationKit';
import { CryptoBridge } from '../crypto/CryptoBridge';
import { CryptoUtil } from '../crypto/CryptoUtil';
import { Preferences } from '../storage/Preferences';
import { SecureStore } from '../storage/SecureStore';
import { S } from '../app/AppStrings';

export type LockMode = 'off' | 'device' | 'pin' | 'password';
interface LockPolicy {
  mode: LockMode;
  timeout: number;
  salt: string;
  verifier: string;
}

export class AppLock {
  private static policy: LockPolicy | undefined;
  private static ready: boolean = false;
  private static backgroundAt: number | undefined;
  private static generation: number = 0;
  private static verifying: boolean = false;

  static mode(): LockMode { return AppLock.policy?.mode ?? 'off'; }
  static timeout(): number { return AppLock.policy?.timeout ?? 0; }

  static async init(): Promise<void> {
    const stored = await SecureStore.get('app_lock_policy');
    if (stored === undefined && await SecureStore.contains('app_lock_policy')) { throw new Error('Unreadable lock policy'); }
    const policy = stored === undefined ? undefined : JSON.parse(stored) as LockPolicy;
    if (policy !== undefined && (!policy || !['device', 'pin', 'password'].includes(policy.mode) ||
      ![0, 30, 60, 300].includes(policy.timeout))) { throw new Error('Invalid lock configuration'); }
    AppLock.policy = policy;
    AppLock.ready = true;
    AppStorage.setOrCreate<boolean>('appLocked', policy !== undefined);
  }

  static background(): void {
    AppLock.backgroundAt = Date.now();
    AppLock.generation++;
    if (AppLock.policy && AppLock.timeout() === 0) { AppStorage.setOrCreate<boolean>('appLocked', true); }
    AppStorage.setOrCreate<boolean>('appInBackground', true);
  }

  static foreground(): void {
    const then = AppLock.backgroundAt;
    if (then !== undefined && AppLock.policy && (Date.now() < then || Date.now() - then >= AppLock.timeout() * 1000)) {
      AppStorage.setOrCreate<boolean>('appLocked', true);
    }
    AppLock.backgroundAt = undefined;
    AppStorage.setOrCreate<boolean>('appInBackground', false);
  }

  private static deviceTypes(): userAuth.UserAuthType[] {
    if (!canIUse('SystemCapability.UserIAM.UserAuth.Core')) { return []; }
    const types: userAuth.UserAuthType[] = [];
    for (const type of [userAuth.UserAuthType.FINGERPRINT, userAuth.UserAuthType.FACE, userAuth.UserAuthType.PIN]) {
      try { userAuth.getAvailableStatus(type, userAuth.AuthTrustLevel.ATL1); types.push(type); }
      catch (error) {
        const code = (error as BusinessError).code;
        if (code !== userAuth.UserAuthResultCode.TYPE_NOT_SUPPORT &&
          code !== userAuth.UserAuthResultCode.TRUST_LEVEL_NOT_SUPPORT &&
          code !== userAuth.UserAuthResultCode.NOT_ENROLLED) { throw error as Error; }
      }
    }
    return types;
  }

  private static async deviceAuth(types: userAuth.UserAuthType[] = AppLock.deviceTypes()): Promise<boolean> {
    if (!types.length) { return false; }
    const instance = userAuth.getUserAuthInstance({ challenge: CryptoBridge.randomBytes(16),
      authType: types, authTrustLevel: userAuth.AuthTrustLevel.ATL1 }, { title: S.appLock() });
    return new Promise<boolean>((resolve, reject) => {
      const listener: userAuth.IAuthCallback = { onResult: (result: userAuth.UserAuthResult) => {
        instance.off('result', listener);
        resolve(result.result === userAuth.UserAuthResultCode.SUCCESS);
      } };
      instance.on('result', listener);
      try { instance.start(); } catch (e) { instance.off('result', listener); reject(e as Error); }
    });
  }

  private static async verifier(secret: string, salt: string): Promise<string> {
    const bytes = CryptoUtil.utf8Encode(secret);
    try {
      const hash = await CryptoUtil.deriveKey(bytes, CryptoUtil.base642bin(salt), 32 * 1024 * 1024, 3);
      try { return CryptoUtil.bin2base64(hash); } finally { hash.fill(0); }
    } finally { bytes.fill(0); }
  }

  static async verify(secret: string): Promise<boolean> {
    if (!AppLock.ready || AppLock.verifying) { return false; }
    const policy = AppLock.policy;
    if (!policy) { return true; }
    AppLock.verifying = true;
    try {
      if (policy.mode === 'device') { return await AppLock.deviceAuth(); }
      const lastAttempt = await Preferences.getIntOr('lockRetryAfter', 0);
      if (Date.now() < lastAttempt) { return false; }
      const attempts = await Preferences.getIntOr('lockAttempts', 0);
      await Preferences.setInt('lockAttempts', attempts + 1);
      if (attempts >= 4) {
        await Preferences.setInt('lockRetryAfter', Date.now() + Math.min(300, 5 * (attempts - 3)) * 1000);
      }
      if (await AppLock.verifier(secret, policy.salt) !== policy.verifier) { return false; }
      await Preferences.remove('lockAttempts');
      await Preferences.remove('lockRetryAfter');
      return true;
    } finally { AppLock.verifying = false; }
  }

  static async authorizeAction(requestCredential: () => Promise<string | undefined>): Promise<boolean> {
    const generation = AppLock.generation;
    if (!AppLock.ready || AppLock.backgroundAt !== undefined ||
      AppStorage.get<boolean>('appLocked') !== false) { return false; }
    let verified: boolean;
    if (!AppLock.policy) {
      const types = AppLock.deviceTypes();
      verified = !types.length || await AppLock.deviceAuth(types);
    } else if (AppLock.policy.mode === 'device') {
      verified = await AppLock.verify('');
    } else {
      const credential = await requestCredential();
      verified = credential !== undefined && await AppLock.verify(credential);
    }
    return verified && generation === AppLock.generation && AppLock.backgroundAt === undefined;
  }

  static async unlock(secret: string): Promise<boolean> {
    const generation = AppLock.generation;
    if (!await AppLock.verify(secret) || generation !== AppLock.generation || AppLock.backgroundAt !== undefined) { return false; }
    AppStorage.setOrCreate<boolean>('appLocked', false);
    return true;
  }

  static async configure(mode: LockMode, timeout: number, secret: string, current: string): Promise<void> {
    const generation = AppLock.generation;
    if (!AppLock.ready || !await AppLock.verify(current)) { throw new Error('Authentication required'); }
    if (![0, 30, 60, 300].includes(timeout)) { throw new Error('Invalid timeout'); }
    const policy: LockPolicy = { mode: mode, timeout: timeout, salt: '', verifier: '' };
    if (mode === 'device' && !await AppLock.deviceAuth()) { throw new Error('Device lock unavailable'); }
    if (mode === 'pin' || mode === 'password') {
      if ((mode === 'pin' && !/^\d{4,12}$/.test(secret)) || (mode === 'password' && secret.length < 8)) {
        throw new Error('Invalid lock credential');
      }
      policy.salt = CryptoUtil.bin2base64(CryptoUtil.getSaltToDeriveKey());
      policy.verifier = await AppLock.verifier(secret, policy.salt);
    }
    if (generation !== AppLock.generation || AppLock.backgroundAt !== undefined) { throw new Error('Authentication interrupted'); }
    if (mode === 'off') {
      await SecureStore.delete('app_lock_policy');
      AppLock.policy = undefined;
    } else {
      await SecureStore.set('app_lock_policy', JSON.stringify(policy));
      AppLock.policy = policy;
    }
  }
}
