/**
 * ImportPage — mirror of upstream `ui/settings/data/import_page.dart` flow:
 * pick a source → pick file → parse → save codes (sync after import).
 */
import {
  CalloutBanner,
  InsetDivider,
  PageHeader,
  SectionHeader,
} from '../components/NativeControls';
import { promptAction } from '@kit.ArkUI';
import { picker } from '@kit.CoreFileKit';
import { Configuration } from '../account/Configuration';
import { ImportFileReader } from '../storage/ImportFileReader';
import { common } from '@kit.AbilityKit';
import { Router } from './Router.ets';
import { S } from '../app/AppStrings';
import { ImportService, IncorrectPasswordError } from '../services/ImportService';
import { AuthenticatorService } from '../services/AuthenticatorService';
import { Toast } from '../utils/Toast';
import { GoogleAuthImport, GoogleMigrationTracker } from '../services/GoogleAuthImport';
import { AuthenticatorImport, ImportPasswordRequired, importOtpAuth } from '../services/AuthenticatorImport';
import { Code } from '../models/Code';
import { promptPassword as promisePasswordImport } from '../utils/Prompts.ets';
import { LayoutMetrics, Radius, Space, TypeScale } from '../theme/DesignTokens';

class ImportSourceItem {
  label: string;
  kind: number;
  badge: string;

  constructor(label: string, kind: number, badge: string = '') {
    this.label = label;
    this.kind = kind;
    this.badge = badge;
  }
}

@Component
export struct ImportPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State busy: boolean = false;

  private standardSources(): ImportSourceItem[] {
    return [
      new ImportSourceItem('Ente Auth (Encrypted)', 1, S.recommended()),
      new ImportSourceItem(S.exportPlainTitle(), 0),
    ];
  }

  private thirdPartySources(): ImportSourceItem[] {
    return [
      new ImportSourceItem('Google Authenticator', 2),
      new ImportSourceItem('Bitwarden', 3),
      new ImportSourceItem('LastPass Authenticator', 4),
      new ImportSourceItem('Raivo OTP', 5),
      new ImportSourceItem('2FAS Authenticator', 10),
      new ImportSourceItem('Aegis Authenticator', 11),
      new ImportSourceItem('andOTP', 12),
      new ImportSourceItem('Proton Authenticator', 13),
      new ImportSourceItem('OTP Auth', 14),
      new ImportSourceItem('Open Authenticator', 15),
    ];
  }

  build() {
    Column() {
      PageHeader({
        title: S.import(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column() {
          CalloutBanner({
            message: S.importGuideHint(),
            tone: 'info',
            symbol: $r('sys.symbol.download'),
          })

          if (this.busy) {
            Row({ space: 10 }) {
              LoadingProgress().width(20).height(20).color($r('app.color.accent'))
              Text(S.pleaseWait())
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: Space.md })
          }

          SectionHeader({ title: S.importFromEnte() })
          Column() {
            ForEach(this.standardSources(), (item: ImportSourceItem, idx: number) => {
              ImportRow({
                label: item.label,
                badge: item.badge,
                kind: item.kind,
                isLast: idx === this.standardSources().length - 1,
                rowEnabled: !this.busy,
                onTap: (k: number) => { this.pickAndImport(k); },
              })
            }, (item: ImportSourceItem) => `${item.kind}_${item.label}`)
          }
          .width('100%')
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))
          .clip(true)

          SectionHeader({ title: S.importFromOtherApps() })
          Column() {
            ForEach(this.thirdPartySources(), (item: ImportSourceItem, idx: number) => {
              ImportRow({
                label: item.label,
                badge: item.badge,
                kind: item.kind,
                isLast: idx === this.thirdPartySources().length - 1,
                rowEnabled: !this.busy,
                onTap: (k: number) => { this.pickAndImport(k); },
              })
            }, (item: ImportSourceItem) => `${item.kind}_${item.label}`)
          }
          .width('100%')
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))
          .clip(true)
        }
        .width('100%')
        .constraintSize({ maxWidth: LayoutMetrics.listMaxWidth })
        .padding({
          left: LayoutMetrics.pageGutter,
          right: LayoutMetrics.pageGutter,
          top: Space.xs,
          bottom: Space.xl + this.getUIContext().px2vp(this.bottomPx),
        })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page'))
  }

  private async pickAndImport(kind: number): Promise<void> {
    if (this.busy) {
      return;
    }
    if (kind === 2) {
      const choice = await promptAction.showDialog({
        title: S.googleAuthenticatorName(),
        buttons: [
          { text: S.scan(), color: $r('app.color.accent') },
          { text: S.importFile(), color: $r('app.color.accent') },
        ],
      });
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
            buttons: [{ text: S.ok(), color: $r('app.color.accent') }],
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
      buttons: [{ text: S.ok(), color: $r('app.color.accent') }],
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
  @Prop label: string = '';
  @Prop badge: string = '';
  @Prop kind: number = 0;
  @Prop isLast: boolean = true;
  @Prop rowEnabled: boolean = true;
  onTap: (kind: number) => void = (k: number) => {
  };

  build() {
    Column() {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 10 }) {
          Text(this.label)
            .fontSize(TypeScale.body)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.badge.length > 0) {
            Text(this.badge)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.accent'))
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(Radius.pill)
              .backgroundColor($r('app.color.accent_surface'))
          }
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([$r('app.color.text_tertiary')])
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.md, top: 14, bottom: 14 })
      }
      .width('100%')
      .constraintSize({ minHeight: LayoutMetrics.rowMinHeight })
      .backgroundColor(Color.Transparent)
      .enabled(this.rowEnabled)
      .opacity(this.rowEnabled ? 1 : 0.45)
      .onClick(() => {
        this.onTap(this.kind);
      })

      if (!this.isLast) {
        InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
      }
    }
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
