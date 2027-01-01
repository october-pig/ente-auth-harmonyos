/**
 * ImportPage — mirror of upstream `ui/settings/data/import_page.dart` flow:
 * pick a source → pick file → parse → save codes (sync after import).
 * Formats: Plain text, Ente Auth (Encrypted), Google Authenticator,
 * Bitwarden, LastPass, Raivo OTP, 2FAS, Aegis, andOTP, Proton, OTP Auth
 * and Open Authenticator.
 */
import { PageHeader } from '../components/NativeControls';
import { promptAction } from '@kit.ArkUI';
import { picker } from '@kit.CoreFileKit';
import { Configuration } from '../account/Configuration';
import { ImportFileReader } from '../storage/ImportFileReader';
import { common } from '@kit.AbilityKit';
import { Router } from './Router.ets';
import { S } from '../app/AppStrings';
import { ImportService, IncorrectPasswordError, ImportEntryParseException } from '../services/ImportService';
import { AuthenticatorService } from '../services/AuthenticatorService';
import { Toast } from '../utils/Toast';
import { GoogleAuthImport, GoogleMigrationTracker } from '../services/GoogleAuthImport';
import { AuthenticatorImport, ImportPasswordRequired, importOtpAuth } from '../services/AuthenticatorImport';
import { Code } from '../models/Code';
import { promptPassword as promisePasswordImport } from '../utils/Prompts.ets';

@Component
export struct ImportPage {
  @State busy: boolean = false;

  build() {
    Column() {
      PageHeader({ title: S.import(), onBack: () => { Router.back(); } })

      Scroll() {
        Column() {
          ForEach([
            ['Plain text', 0],
            ['Ente Auth (Encrypted)', 1],
            ['Google Authenticator', 2],
            ['Bitwarden', 3],
            ['LastPass Authenticator', 4],
            ['Raivo OTP', 5],
            ['2FAS Authenticator', 10],
            ['Aegis Authenticator', 11],
            ['andOTP', 12],
            ['Proton Authenticator', 13],
            ['OTP Auth', 14],
            ['Open Authenticator', 15],
          ] as Array<[string, number]>, (row: [string, number]) => {
            ImportRow({
              label: row[0],
              kind: row[1],
              onTap: (k: number) => {
                this.pickAndImport(k);
              },
            })
          }, (row: [string, number]) => row[0])
        }
        .width('100%')
      }
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
  }

  private async pickAndImport(kind: number): Promise<void> {
    if (this.busy) {
      return;
    }
    if (kind === 2) {
      const choice = await promptAction.showDialog({ title: S.googleAuthenticatorName(),
        buttons: [{ text: S.scan(), color: $r('app.color.accent') }, { text: S.importFile(), color: $r('app.color.accent') }] });
      if (choice.index === 0) { Router.push('scanner', undefined); return; }
      if (choice.index !== 1) { return; }
    }
    this.busy = true;
    const revision = Configuration.instance.getAccountRevision();
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const docPicker = new picker.DocumentViewPicker(context);
      const selectOptions: picker.DocumentSelectOptions = { maxSelectNumber: 1 };
      const uris: string[] = await docPicker.select(selectOptions);
      if (uris === undefined || uris.length === 0) {
        return;
      }
      const bytes = await ImportFileReader.read(uris[0]);
      try {
        Configuration.instance.assertAccountWork(revision);
        await this.handleContent(kind, (kind === 12 || kind === 14) ? '' : decodeUtf8(bytes), bytes, revision);
      } finally { bytes.fill(0); }
    } catch (e) {
      if (!(e as Error).message.includes('cancelled')) {
        Toast.show(`${S.error()}`);
      }
    } finally {
      this.busy = false;
    }
  }

  private async handleContent(kind: number, content: string, bytes: Uint8Array, revision: number): Promise<void> {
    let codes: Code[];
    if (kind === 0) {
      codes = ImportService.parsePlainText(content);
    } else if (kind === 1) {
      const result = await this.promptPassword();
      if (result === undefined) {
        return;
      }
      try {
        codes = await ImportService.parseEnteEncrypted(content, result);
      } catch (e) {
        if (e instanceof IncorrectPasswordError) {
          promptAction.showDialog({
            title: S.error(),
            message: S.incorrectPasswordRetry(),
            buttons: [{ text: S.ok(), color: '#4E5BA6' }],
          });
          return;
        }
        throw e as Error;
      }
    } else if (kind === 2) {
      const tracker = new GoogleMigrationTracker();
      let assembled: Code[] | undefined;
      for (const line of content.trim().split(/\r?\n/)) {
        if (assembled !== undefined) { throw new Error('Multiple Google exports'); }
        assembled = tracker.add(GoogleAuthImport.parseMigration(line.trim()));
      }
      if (assembled === undefined) { throw new Error('Incomplete Google export'); }
      codes = assembled;
    } else if (kind === 3) {
      codes = ImportService.parseBitwarden(content);
    } else if (kind === 4) {
      codes = ImportService.parseLastPass(content);
    } else if (kind === 5) {
      codes = ImportService.parseRaivo(content);
    } else {
      try { codes = await this.parseBackup(kind, content, bytes); }
      catch (e) {
        if (!(e instanceof ImportPasswordRequired)) { throw e as Error; }
        const password = await this.promptPassword();
        if (password === undefined) { return; }
        codes = await this.parseBackup(kind, content, bytes, password);
      }
    }
    Configuration.instance.assertAccountWork(revision);
    const count = await ImportService.saveImportedCodes(codes);
    if (count > 0) {
      AuthenticatorService.instance.onlineSync();
    }
    promptAction.showDialog({
      title: S.importSuccessTitle(),
      message: S.importedCount(count),
      buttons: [{ text: S.ok(), color: '#4E5BA6' }],
    });
  }

  private async parseBackup(kind: number, content: string, bytes: Uint8Array, password?: string): Promise<Code[]> {
    if (kind === 10) { return AuthenticatorImport.twoFas(content, password); }
    if (kind === 11) { return AuthenticatorImport.aegis(content, password); }
    if (kind === 12) { return AuthenticatorImport.andOtp(bytes, password); }
    if (kind === 13) { return AuthenticatorImport.proton(content, password); }
    if (kind === 14) { return importOtpAuth(bytes, password); }
    if (kind === 15) { return AuthenticatorImport.openAuthenticator(content, password); }
    throw new Error('Unsupported backup');
  }

  private promptPassword(): Promise<string | undefined> {
    return promisePasswordImport(false);
  }
}

@Component
struct ImportRow {
  label: string = '';
  kind: number = 0;
  onTap: (kind: number) => void = (k: number) => {
  };

  build() {
    Row() {
      Text(this.label)
        .fontSize(16)
        .fontColor('#1A1A1A')
        .layoutWeight(1)
      Text('›').fontSize(15).fontColor($r('sys.color.ohos_id_color_secondary'))
    }
    .width('100%')
    .height(50)
    .padding({ left: 24, right: 24 })
    .onClick(() => {
      this.onTap(this.kind);
    })
  }
}

function decodeUtf8(bytes: Uint8Array): string {
  let out: string = '';
  let i: number = 0;
  while (i < bytes.length) {
    const b0 = bytes[i];
    if (b0 < 0x80) {
      out += String.fromCharCode(b0);
      i++;
    } else if ((b0 & 0xE0) === 0xC0) {
      out += String.fromCharCode(((b0 & 0x1F) << 6) | (bytes[i + 1] & 0x3F));
      i += 2;
    } else if ((b0 & 0xF0) === 0xE0) {
      out += String.fromCharCode(((b0 & 0x0F) << 12) | ((bytes[i + 1] & 0x3F) << 6) | (bytes[i + 2] & 0x3F));
      i += 3;
    } else {
      const cp: number = ((b0 & 0x07) << 18) | ((bytes[i + 1] & 0x3F) << 12) |
        ((bytes[i + 2] & 0x3F) << 6) | (bytes[i + 3] & 0x3F);
      const adj: number = cp - 0x10000;
      out += String.fromCharCode(0xD800 + (adj >> 10), 0xDC00 + (adj & 0x3FF));
      i += 4;
    }
  }
  return out;
}