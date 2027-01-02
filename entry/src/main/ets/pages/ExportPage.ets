/**
 * ExportPage + PasswordPromptPage + misc small pages: export (encrypted /
 * plain text / HTML), QR sheet, share sheet, reorder, duplicates, tag input.
 */
import {
  BusyButton,
  EmptyStateView,
  FormFieldLabel,
  IconAction,
  InsetDivider,
  PageHeader,
  SectionHeader,
} from '../components/NativeControls';
import { BrandBadge } from '../components/BrandIcon';
import { picker } from '@kit.CoreFileKit';
import { ExportFileWriter } from '../storage/ExportFileWriter';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { createCodeShareLink } from '../services/CodeShare';
import { common } from '@kit.AbilityKit';
import { Code } from '../models/Code';
import { Router, resolveTagInput } from './Router.ets';
import { S } from '../app/AppStrings';
import { EnteExport, ExportResult } from '../services/EnteExport';
import { CodeStore } from '../store/CodeStore';
import { AuthenticatorService, UnreadableAuthenticatorDataError } from '../services/AuthenticatorService';
import { Toast } from '../utils/Toast';
import { ConfirmDialog } from './HomePage.ets';
import { promptPassword, resolvePasswordPrompt } from '../utils/Prompts.ets';
import { ConfirmParam, CodeParam, TagsParam, CodesParam } from './PageParams.ets';
import { LayoutMetrics, Radius, Space, TypeScale } from '../theme/DesignTokens';

@Component
export struct ExportPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State busy: boolean = false;
  @State password: string = '';

  build() {
    Column() {
      PageHeader({
        title: S.export(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column() {
          Column() {
            ExportOption({
              symbol: $r('sys.symbol.lock_shield'),
              label: S.exportEncryptedTitle(),
              description: S.exportEncryptedDesc(),
              badge: S.recommended(),
              accent: true,
              rowEnabled: !this.busy,
              isLast: false,
              onTap: () => { this.exportEncrypted(); },
            })
            ExportOption({
              symbol: $r('sys.symbol.doc_plaintext'),
              label: S.exportPlainTitle(),
              description: S.exportPlainDesc(),
              rowEnabled: !this.busy,
              isLast: false,
              onTap: () => { this.exportPlain(); },
            })
            ExportOption({
              symbol: $r('sys.symbol.doc_text'),
              label: S.exportHtmlTitle(),
              description: S.exportHtmlDesc(),
              rowEnabled: !this.busy,
              isLast: true,
              onTap: () => { this.exportHtml(); },
            })
          }
          .width('100%')
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))
          .clip(true)

          if (this.busy) {
            Row({ space: 10 }) {
              LoadingProgress().width(20).height(20).color($r('app.color.accent'))
              Text(S.pleaseWait())
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: Space.lg })
          }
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

  private async saveFile(result: ExportResult): Promise<void> {
    const context = getContext(this) as common.UIAbilityContext;
    const docPicker = new picker.DocumentViewPicker(context);
    const saveOptions: picker.DocumentSaveOptions = { newFileNames: [result.fileName] };
    const uris: string[] = await docPicker.save(saveOptions);
    if (uris === undefined || uris.length === 0) {
      return;
    }
    const bytes: Uint8Array = utf8Encode(result.content);
    try { await ExportFileWriter.write(uris[0], bytes); }
    finally { bytes.fill(0); }
    Toast.show(S.export());
  }

  private async exportEncrypted(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const password: string | undefined = await promptPassword(false);
      if (password === undefined) {
        return;
      }
      if (password.length < 4) {
        Toast.show(S.passwordTooShort());
        return;
      }
      const result: ExportResult = await EnteExport.exportEncrypted(password,
        getContext(this) as common.UIAbilityContext);
      await this.saveFile(result);
    } catch (e) {
      Toast.show(e instanceof UnreadableAuthenticatorDataError ? S.unableToReadCodes() : S.somethingWentWrong());
    } finally {
      this.busy = false;
    }
  }

  private async exportPlain(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const ok = await ConfirmDialog.show(S.warning(),
        S.plainTextExportWarning(),
        S.ok());
      if (!ok) {
        return;
      }
      const result: ExportResult = await EnteExport.exportPlainText();
      await this.saveFile(result);
    } catch (e) {
      Toast.show(e instanceof UnreadableAuthenticatorDataError ? S.unableToReadCodes() : S.somethingWentWrong());
    } finally {
      this.busy = false;
    }
  }

  private async exportHtml(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const ok = await ConfirmDialog.show(S.warning(),
        S.plainHtmlExportWarning(),
        S.ok());
      if (!ok) {
        return;
      }
      const result: ExportResult = await EnteExport.exportHtml();
      await this.saveFile(result);
    } catch (e) {
      Toast.show(e instanceof UnreadableAuthenticatorDataError ? S.unableToReadCodes() : S.somethingWentWrong());
    } finally {
      this.busy = false;
    }
  }
}

/** Password prompt page (used by encrypted import/export when no in-place field). */
@Component
export struct PasswordPromptPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State password: string = '';
  @State confirm: string = '';
  @State mode: number = 0;

  aboutToAppear(): void {
    const param = Router.currentParam() as ConfirmParam | undefined;
    if (param !== undefined && param.confirm) {
      this.mode = 1;
    }
  }

  aboutToDisappear(): void {
    this.password = '';
    this.confirm = '';
    resolvePasswordPrompt(undefined);
  }

  private submit(): void {
    if (this.mode === 1 && this.password !== this.confirm) {
      Toast.show(S.passwordsDoNotMatch());
      return;
    }
    resolvePasswordPrompt(this.password);
    Router.back();
  }

  build() {
    Column() {
      PageHeader({
        title: S.password(),
        onBack: () => {
          resolvePasswordPrompt(undefined);
          Router.back();
        },
      })

      Scroll() {
        Column({ space: Space.md }) {
          Column() {
            FormFieldLabel({ label: S.password(), topMargin: 0 })
            TextInput({ text: this.password, placeholder: S.password() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Password)
              .onChange((v: string) => { this.password = v; })
              .onSubmit(() => {
                if (this.mode === 0) { this.submit(); }
              })

            if (this.mode === 1) {
              FormFieldLabel({ label: S.confirmPassword(), topMargin: 14 })
              TextInput({ text: this.confirm, placeholder: S.confirmPassword() })
                .height(LayoutMetrics.inputHeight)
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.surface_secondary'))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .type(InputType.Password)
                .onChange((v: string) => { this.confirm = v; })
                .onSubmit(() => { this.submit(); })
            }
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          BusyButton({
            label: S.continuePage(),
            busy: false,
            onAction: () => { this.submit(); },
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
        .padding({
          left: Space.lg,
          right: Space.lg,
          top: Space.md,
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
}

/** QR sheet page (ScanKit-compatible high-contrast QR frame). */
@Component
export struct QrPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State qrSource: string = '';
  @State issuer: string = '';
  @State account: string = '';
  @State iconSrc: string = '';
  @State iconId: string = '';
  @State ready: boolean = false;
  private code: Code | undefined = undefined;

  aboutToAppear(): void {
    const param = Router.currentParam() as CodeParam | undefined;
    if (param !== undefined && param.code !== undefined) {
      this.code = param.code;
      this.issuer = this.code.issuer;
      this.account = this.code.account;
      this.iconSrc = this.code.display.iconSrc;
      this.iconId = this.code.display.iconID;
      this.qrSource = this.code.rawData.replaceAll('algorithm=Algorithm.', 'algorithm=')
        .replaceAll('algorithm=sha1', 'algorithm=SHA1')
        .replaceAll('algorithm=sha256', 'algorithm=SHA256')
        .replaceAll('algorithm=sha512', 'algorithm=SHA512');
      this.ready = true;
    }
  }

  build() {
    Column() {
      PageHeader({ title: S.qrCode(), onBack: () => { Router.back(); } })
      if (this.ready) {
        Column({ space: Space.md }) {
          // Always pure white QR quiet zone for reliable scanning in dark mode
          Column({ space: Space.md }) {
            Row({ space: 10 }) {
              BrandBadge({
                large: false,
                issuer: this.issuer,
                account: this.account,
                source: this.iconSrc,
                brandId: this.iconId,
                trailingSpace: 0,
              })
              Column({ space: 2 }) {
                Text(this.issuer.length > 0 ? this.issuer : this.account)
                  .fontSize(17)
                  .fontWeight(600)
                  .fontColor($r('app.color.text_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.issuer.length > 0 && this.account.length > 0) {
                  Text(this.account)
                    .fontSize(13)
                    .fontColor($r('app.color.text_secondary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')

            Stack() {
              QrImage({ data: this.qrSource })
            }
            .padding(20)
            .borderRadius(Radius.group)
            .backgroundColor(Color.White)

            Text(S.qrScanHint())
              .fontSize(13)
              .lineHeight(18)
              .fontColor($r('app.color.text_secondary'))
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .constraintSize({ maxWidth: 340 })
          .padding(Space.lg)
          .borderRadius(24)
          .backgroundColor($r('app.color.surface'))
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .padding({
          left: Space.lg,
          right: Space.lg,
          bottom: Space.xl + this.getUIContext().px2vp(this.bottomPx),
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page'))
  }
}

@Component
struct QrImage {
  @Prop data: string = '';

  build() {
    QRCode(this.data)
      .width(236)
      .height(236)
      .color(Color.Black)
      .backgroundColor(Color.White)
  }
}

@Component
export struct SharePage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  private codes: Code[] = [];
  @State minutes: number = 5;
  @State busy: boolean = false;
  private visible: boolean = false;

  aboutToAppear(): void {
    this.visible = true;
    const param = Router.currentParam();
    if (param instanceof CodesParam) { this.codes = param.codes; }
    else if (param instanceof CodeParam && param.code !== undefined) { this.codes = [param.code]; }
  }

  aboutToDisappear(): void { this.visible = false; }

  private async share(): Promise<void> {
    if (this.busy || this.codes.length === 0) { return; }
    this.busy = true;
    try {
      const links: string[] = [];
      for (const code of this.codes) {
        links.push(await createCodeShareLink(code, this.minutes));
        if (!this.visible) { return; }
      }
      const data = new systemShare.SharedData({
        utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT,
        content: links.join('\n'),
      });
      await new systemShare.ShareController(data).show(getContext(this) as common.UIAbilityContext, {});
    } catch (_error) {
      if (this.visible) { Toast.show(S.somethingWentWrong()); }
    } finally {
      if (this.visible) { this.busy = false; }
    }
  }

  build() {
    Column() {
      PageHeader({
        title: S.share(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column({ space: Space.md }) {
          SectionHeader({ title: S.shareDuration(), topPadding: 4 })
          Column() {
            ForEach([2, 5, 10], (minutes: number, idx: number) => {
              Column() {
                Button({ type: ButtonType.Normal }) {
                  Row() {
                    Text(S.shareMinutes(minutes))
                      .fontSize(TypeScale.body)
                      .fontWeight(this.minutes === minutes ? FontWeight.Medium : FontWeight.Regular)
                      .fontColor(this.minutes === minutes ? $r('app.color.accent') : $r('app.color.text_primary'))
                      .layoutWeight(1)
                    if (this.minutes === minutes) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(18)
                        .fontColor([$r('app.color.accent')])
                    }
                  }
                  .width('100%')
                  .padding({ left: Space.md, right: Space.md, top: 14, bottom: 14 })
                }
                .width('100%')
                .constraintSize({ minHeight: LayoutMetrics.rowMinHeight })
                .backgroundColor(Color.Transparent)
                .enabled(!this.busy)
                .onClick(() => { this.minutes = minutes; })

                if (idx < 2) {
                  InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
                }
              }
            }, (minutes: number) => minutes.toString())
          }
          .width('100%')
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))
          .clip(true)

          BusyButton({
            label: S.share(),
            busy: this.busy,
            onAction: () => { this.share(); },
          })
            .margin({ top: Space.xs })
        }
        .width('100%')
        .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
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
}

/** Reorder page — manual sort (display.position persistence). */
@Component
export struct ReorderPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State codes: Code[] = [];

  aboutToAppear(): void {
    const param = Router.currentParam() as CodesParam | undefined;
    if (param !== undefined) {
      const all = param.codes;
      const candidates: Code[] = [];
      for (let i = 0; i < all.length; i++) {
        const c = all[i];
        if (!c.hasError && !c.isTrashed) {
          candidates.push(c);
        }
      }
      candidates.sort((a: Code, b: Code) => a.display.position - b.display.position);
      this.codes = candidates;
    }
  }

  async move(index: number, delta: number): Promise<void> {
    const target = index + delta;
    if (target < 0 || target >= this.codes.length) {
      return;
    }
    const list = this.codes.slice();
    const item = list.splice(index, 1)[0];
    list.splice(target, 0, item);
    this.codes = list;
    await CodeStore.instance.saveUpadedIndexes(list, await AuthenticatorService.instance.getAccountMode());
  }

  build() {
    Column() {
      PageHeader({ title: S.customOrder(), onBack: () => { Router.back(); } })

      List() {
        ListItemGroup() {
          ForEach(this.codes, (code: Code, index: number) => {
            ListItem() {
              Column() {
                Row({ space: 8 }) {
                  BrandBadge({
                    large: false,
                    issuer: code.issuer,
                    account: code.account,
                    source: code.display.iconSrc,
                    brandId: code.display.iconID,
                    trailingSpace: 4,
                  })
                  Column({ space: 2 }) {
                    Text(code.issuer || code.account)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text_primary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (code.issuer && code.account) {
                      Text(code.account)
                        .fontSize(13)
                        .fontColor($r('app.color.text_secondary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  IconAction({
                    symbol: $r('sys.symbol.chevron_up'),
                    label: S.moveTagUp(),
                    actionEnabled: index > 0,
                    onAction: () => { this.move(index, -1); },
                  })
                  IconAction({
                    symbol: $r('sys.symbol.chevron_down'),
                    label: S.moveTagDown(),
                    actionEnabled: index < this.codes.length - 1,
                    onAction: () => { this.move(index, 1); },
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                .padding({ left: Space.md, right: Space.xs, top: 10, bottom: 10 })

                if (index < this.codes.length - 1) {
                  InsetDivider({ insetStart: 62, insetEnd: Space.md })
                }
              }
            }
          }, (code: Code) => code.selectionKey)
        }
        .borderRadius(Radius.group)
        .backgroundColor($r('app.color.surface'))
        .clip(true)
      }
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: LayoutMetrics.listMaxWidth })
      .padding({ left: LayoutMetrics.pageGutter, right: LayoutMetrics.pageGutter, top: Space.xs })
      .scrollBar(BarState.Off)

      Column() {
        BusyButton({
          label: S.done(),
          busy: false,
          onAction: () => { Router.back(); },
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: LayoutMetrics.listMaxWidth })
      .padding({
        left: LayoutMetrics.pageGutter,
        right: LayoutMetrics.pageGutter,
        top: Space.sm,
        bottom: Space.md + this.getUIContext().px2vp(this.bottomPx),
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.page'))
  }
}

/** Tag input page — returns the entered tag via resolveTagInput. */
@Component
export struct TagInputPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State tag: string = '';
  @State existingTags: string[] = [];

  aboutToAppear(): void {
    const param = Router.currentParam() as TagsParam | undefined;
    if (param !== undefined && param.tags !== undefined) {
      this.existingTags = param.tags.slice();
    }
  }

  private submitTag(value: string): void {
    const trimmed: string = value.trim();
    if (trimmed.length === 0) {
      Toast.show(S.tag());
      return;
    }
    resolveTagInput(trimmed);
    Router.back();
  }

  build() {
    Column() {
      PageHeader({
        title: S.createNewTag(),
        onBack: () => {
          resolveTagInput('');
          Router.back();
        },
      })

      Scroll() {
        Column({ space: Space.md }) {
          Column() {
            FormFieldLabel({ label: S.tag(), topMargin: 0 })
            TextInput({ text: this.tag, placeholder: S.tag() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .maxLength(100)
              .onChange((v: string) => { this.tag = v; })
              .onSubmit(() => { this.submitTag(this.tag); })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          if (this.existingTags.length > 0) {
            Column({ space: 8 }) {
              Text(S.tags())
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.existingTags, (existing: string) => {
                  Button(existing, { type: ButtonType.Normal })
                    .height(32)
                    .padding({ left: 14, right: 14 })
                    .margin({ right: 8, bottom: 8 })
                    .borderRadius(16)
                    .fontSize(13)
                    .fontColor($r('app.color.text_primary'))
                    .backgroundColor($r('app.color.surface'))
                    .onClick(() => { this.submitTag(existing); })
                }, (existing: string) => existing)
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 4, right: 4 })
          }

          BusyButton({
            label: S.create(),
            busy: false,
            buttonEnabled: this.tag.trim().length > 0,
            onAction: () => { this.submitTag(this.tag); },
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
        .padding({
          left: Space.lg,
          right: Space.lg,
          top: Space.sm,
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
}

/** Duplicates page — groups by secret_issuer_account, trash all but first. */
@Component
export struct DuplicatesPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State groups: Array<Array<Code>> = [];
  @State loaded: boolean = false;
  @State loadError: boolean = false;

  aboutToAppear(): void {
    this.loadGroups();
  }

  async loadGroups(): Promise<void> {
    let codes: Code[];
    try {
      codes = await CodeStore.instance.getAllCodes();
    } catch (e) {
      this.groups = [];
      this.loadError = true;
      this.loaded = true;
      return;
    }
    this.loadError = false;
    const map: Map<string, Code[]> = new Map<string, Code[]>();
    for (let i = 0; i < codes.length; i++) {
      const c = codes[i];
      if (c.hasError || c.isTrashed) {
        continue;
      }
      const key: string = `${c.secret}_${c.issuer}_${c.account}`;
      let list = map.get(key);
      if (list === undefined) {
        list = [];
        map.set(key, list);
      }
      list.push(c);
    }
    const groups: Array<Array<Code>> = [];
    map.forEach((list: Code[]) => {
      if (list.length > 1) {
        groups.push(list);
      }
    });
    this.groups = groups;
    this.loaded = true;
  }

  build() {
    Column() {
      PageHeader({ title: S.duplicateCodes(), onBack: () => { Router.back(); } })

      if (this.loadError) {
        EmptyStateView({
          symbol: $r('sys.symbol.exclamationmark_triangle'),
          title: S.unableToReadCodes(),
        })
      } else if (!this.loaded) {
        Row() {
          LoadingProgress().width(36).height(36).color($r('app.color.accent'))
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else if (this.groups.length === 0) {
        Column() {
          EmptyStateView({
            symbol: $r('sys.symbol.checkmark_circle_fill'),
            title: S.noDuplicateCodes(),
            accentTone: true,
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ListItemGroup() {
            ForEach(this.groups, (group: Code[], idx: number) => {
              ListItem() {
                Column() {
                  Row({ space: 12 }) {
                    BrandBadge({
                      large: false,
                      issuer: group[0].issuer,
                      account: group[0].account,
                      source: group[0].display.iconSrc,
                      brandId: group[0].display.iconID,
                      trailingSpace: 0,
                    })
                    Column({ space: 2 }) {
                      Text(`${group[0].issuer || group[0].account} (${group.length})`)
                        .fontSize(15)
                        .fontWeight(600)
                        .fontColor($r('app.color.text_primary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (group[0].issuer && group[0].account) {
                        Text(group[0].account)
                          .fontSize(13)
                          .fontColor($r('app.color.text_secondary'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Button(S.deleteDuplicates(), { type: ButtonType.Normal })
                      .height(34)
                      .padding({ left: 12, right: 12 })
                      .borderRadius(Radius.sm)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .backgroundColor($r('app.color.danger_surface'))
                      .fontColor($r('app.color.danger'))
                      .onClick(() => { this.trashDuplicates(group); })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .padding({ left: Space.md, right: Space.md, top: 14, bottom: 14 })

                  if (idx < this.groups.length - 1) {
                    InsetDivider({ insetStart: 66, insetEnd: Space.md })
                  }
                }
              }
            }, (group: Code[]) => `${group[0].selectionKey}_${group.length}`)
          }
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))
          .clip(true)
        }
        .layoutWeight(1)
        .width('100%')
        .constraintSize({ maxWidth: LayoutMetrics.listMaxWidth })
        .scrollBar(BarState.Off)
        .padding({
          left: LayoutMetrics.pageGutter,
          right: LayoutMetrics.pageGutter,
          top: Space.xs,
          bottom: Space.xl + this.getUIContext().px2vp(this.bottomPx),
        })
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.page'))
  }

  private async trashDuplicates(group: Code[]): Promise<void> {
    const count: number = group.length - 1;
    const ok = await ConfirmDialog.show(S.deleteDuplicates(),
      S.moveMultipleToTrashMessage(count), S.delete());
    if (!ok) {
      return;
    }
    for (let i = 1; i < group.length; i++) {
      const c = group[i];
      const updated = c.copyWith(undefined, undefined, undefined, undefined, undefined,
        undefined, undefined, undefined, c.display.copyWith(undefined, true));
      await CodeStore.instance.addCode(updated, false);
    }
    await AuthenticatorService.instance.onlineSync();
    this.loadGroups();
  }
}

/** Helpers */
function utf8Encode(s: string): Uint8Array {
  const out: number[] = [];
  for (let i = 0; i < s.length; i++) {
    let code: number = s.charCodeAt(i);
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < s.length) {
      const low: number = s.charCodeAt(i + 1);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
        i++;
      }
    }
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F));
    } else if (code < 0x10000) {
      out.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F));
    } else {
      out.push(0xF0 | (code >> 18), 0x80 | ((code >> 12) & 0x3F), 0x80 | ((code >> 6) & 0x3F),
        0x80 | (code & 0x3F));
    }
  }
  return Uint8Array.from(out);
}

@Component
struct ExportOption {
  @Prop symbol: Resource = $r('sys.symbol.lock_shield');
  @Prop label: string = '';
  @Prop description: string = '';
  @Prop badge: string = '';
  @Prop accent: boolean = false;
  @Prop rowEnabled: boolean = true;
  @Prop isLast: boolean = true;
  onTap: () => void = () => {};

  build() {
    Column() {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 12 }) {
          Stack() {
            SymbolGlyph(this.symbol)
              .fontSize(19)
              .fontColor([this.accent ? $r('app.color.accent') : $r('app.color.text_secondary')])
          }
          .width(38)
          .height(38)
          .borderRadius(11)
          .backgroundColor(this.accent ? $r('app.color.accent_surface') : $r('app.color.surface_secondary'))

          Column({ space: 3 }) {
            Row({ space: 8 }) {
              Text(this.label)
                .fontSize(TypeScale.body)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
              if (this.badge.length > 0) {
                Text(this.badge)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.accent'))
                  .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                  .borderRadius(Radius.pill)
                  .backgroundColor($r('app.color.accent_surface'))
              }
            }
            if (this.description.length > 0) {
              Text(this.description)
                .fontSize(TypeScale.caption)
                .lineHeight(18)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([$r('app.color.text_tertiary')])
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: Space.md, right: Space.md, top: 14, bottom: 14 })
      }
      .width('100%')
      .backgroundColor(Color.Transparent)
      .enabled(this.rowEnabled)
      .opacity(this.rowEnabled ? 1 : 0.45)
      .onClick(() => { this.onTap(); })

      if (!this.isLast) {
        InsetDivider({ insetStart: 66, insetEnd: Space.md })
      }
    }
  }
}
