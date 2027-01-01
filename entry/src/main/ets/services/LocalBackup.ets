import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs, fileShare, fileUri } from '@kit.CoreFileKit';
import { Preferences } from '../storage/Preferences';
import { Configuration } from '../account/Configuration';
import { CryptoUtil } from '../crypto/CryptoUtil';
import { CodeStore } from '../store/CodeStore';
import { EnteExport } from './EnteExport';
import { ExportFileWriter } from '../storage/ExportFileWriter';

function policy(uri: string): fileShare.PolicyInfo {
  return { uri: uri, operationMode: fileShare.OperationMode.READ_MODE | fileShare.OperationMode.WRITE_MODE };
}

export function backupStamp(now: Date): string {
  const pad = (n: number): string => n.toString().padStart(2, '0');
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}_${pad(now.getHours())}-${pad(now.getMinutes())}-${pad(now.getSeconds())}`;
}

export function backupsToPrune(files: string[]): string[] {
  const pattern = /^ente-auth-(?:manual|daily)-backup-(\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2})(?:-\d{3})?\.json$/;
  const names = files.filter((name: string) => pattern.test(name));
  names.sort((a: string, b: string) => b.split('backup-')[1].localeCompare(a.split('backup-')[1]));
  return names.slice(5);
}

export class LocalBackup {
  private static queue: Promise<void> = Promise.resolve();

  private static enqueue(operation: () => Promise<void>): Promise<void> {
    const task = LocalBackup.queue.then(operation);
    LocalBackup.queue = task.catch(() => {});
    return task;
  }

  static directory(): Promise<string> { return Preferences.getStringOr('autoBackupTreeUri', ''); }
  static usesDownloadDirectory(): Promise<boolean> { return Preferences.getBool('backupDownloadDirectory'); }
  static enabled(): Promise<boolean> { return Preferences.getBool('isAutoBackupEnabled'); }

  static configure(uri: string, password: string, download: boolean): Promise<void> {
    const cfg: Configuration = Configuration.instance;
    const revision = cfg.getAccountRevision();
    return LocalBackup.enqueue(async () => {
      if (!uri || !password) { throw new Error('Missing backup configuration'); }
      const previous = await LocalBackup.directory();
      const previousDownload = await Preferences.getBool('backupDownloadDirectory');
      if (!download) {
        await fileShare.persistPermission([policy(uri)]);
        await fileShare.activatePermission([policy(uri)]);
      }
      try {
        await cfg.withAccountStorage(revision, async () => {
          cfg.assertAccountWork(revision);
          await Preferences.setBool('isAutoBackupEnabled', false);
          await cfg.setBackupPassword(password);
          await Preferences.setString('autoBackupTreeUri', uri);
          await Preferences.setBool('backupDownloadDirectory', download);
          await Preferences.remove('lastBackupDay');
          await Preferences.setBool('isAutoBackupEnabled', true);
        });
      } finally { if (!download) { await fileShare.deactivatePermission([policy(uri)]); } }
      if (previous && previous !== uri && !previousDownload) { await fileShare.revokePermission([policy(previous)]); }
    });
  }

  static disable(): Promise<void> {
    return LocalBackup.enqueue(async () => {
      await Preferences.setBool('isAutoBackupEnabled', false);
      await Configuration.instance.clearBackupPassword();
      const uri = await LocalBackup.directory();
      if (uri && !await Preferences.getBool('backupDownloadDirectory')) { await fileShare.revokePermission([policy(uri)]); }
      await Preferences.remove('autoBackupTreeUri');
    });
  }

  static run(manual: boolean): Promise<void> {
    const cfg: Configuration = Configuration.instance;
    const revision = cfg.getAccountRevision();
    return LocalBackup.enqueue(async () => {
      if (!await LocalBackup.enabled()) { return; }
      cfg.assertAccountWork(revision);
      const now = new Date();
      const stamp = backupStamp(now);
      const day = stamp.slice(0, 10);
      if (!manual && day === await Preferences.getString('lastBackupDay')) { return; }
      const uri = await LocalBackup.directory();
      const password = await cfg.getBackupPassword();
      if (!uri || !password) { throw new Error('Backup directory or password unavailable'); }
      const codes = await CodeStore.instance.getAllCodes(undefined, false);
      if (!codes.length) { if (manual) { throw new Error('No codes to back up'); } return; }
      const lines: string[] = [];
      for (const code of codes) {
        if (code.hasError) { throw new Error('Unreadable entry in backup'); }
        lines.push(JSON.parse(code.toOTPAuthUrlFormat()) as string);
      }
      const encrypted = await EnteExport.encryptContent(lines.join('\n'), password);
      const download = await Preferences.getBool('backupDownloadDirectory');
      if (!download) { await fileShare.activatePermission([policy(uri)]); }
      try {
        await cfg.withAccountStorage(revision, async () => {
          cfg.assertAccountWork(revision);
          const dir = new fileUri.FileUri(uri).path;
          const name = 'ente-auth-' + (manual ? 'manual' : 'daily') + '-backup-' + stamp +
            '-' + now.getMilliseconds().toString().padStart(3, '0') + '.json';
          const temporary = dir + '/.ente-auth-' + CryptoUtil.bin2hex(CryptoUtil.getSaltToDeriveKey()) + '.tmp';
          const finalPath = dir + '/' + name;
          if (await fs.access(finalPath)) { throw new Error('Backup already exists'); }
          const bytes = CryptoUtil.utf8Encode(encrypted);
          const file = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.NOFOLLOW);
          try {
            await ExportFileWriter.finish(file, bytes);
            try {
              await fs.rename(temporary, finalPath);
            } catch (error) {
              // The phone's Download Picker allows creation and deletion, but
              // the document provider can reject an in-directory rename.
              if (!download || (error as BusinessError).code !== 13900012) { throw error as Error; }
              const output = await fs.open(finalPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.NOFOLLOW);
              try {
                await ExportFileWriter.finish(output, bytes);
              } catch (writeError) {
                await fs.unlink(finalPath);
                throw writeError as Error;
              }
            }
          } finally { if (await fs.access(temporary)) { await fs.unlink(temporary); } }
          for (const old of backupsToPrune(await fs.listFile(dir))) { await fs.unlink(dir + '/' + old); }
          if (!manual) { await Preferences.setString('lastBackupDay', day); }
        });
      } finally { if (!download) { await fileShare.deactivatePermission([policy(uri)]); } }
    });
  }
}
