/**
 * SetupSecretKeyPage — manual code entry / edit, mirror of upstream
 * `onboarding/view/setup_enter_secret_key_page.dart` (validation rules and
 * steam detection exact).
 */
import { promptAction } from '@kit.ArkUI';
import { BrandPicker, BrandBadge } from '../components/BrandIcon';
import {
  BusyButton,
  FormFieldLabel,
  InsetDivider,
  PageHeader,
  SectionHeader,
} from '../components/NativeControls';
import { Code } from '../models/Code';
import { websiteHost } from '../models/Websites';
import { CodeDisplay } from '../models/CodeDisplay';
import { OtpType, OtpAlgorithm } from '../otp/OtpTypes';
import { getOTP } from '../otp/TotpUtil';
import { CodeStore } from '../store/CodeStore';
import { Router, TagInputLauncher } from './Router.ets';
import { CodeParam } from './PageParams.ets';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import { ConfirmDialog } from './HomePage.ets';
import { LayoutMetrics, Motion, Radius, Space, TypeScale } from '../theme/DesignTokens';

const MAX_DIGITS: number = 10;
const MIN_DIGITS: number = 1;
const MIN_PERIOD: number = 10;
const MAX_PERIOD: number = 60;
const MAX_NOTE_LENGTH: number = 500;

@Component
export struct SetupSecretKeyPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State issuer: string = '';
  @State secret: string = '';
  @State account: string = '';
  @State notes: string = '';
  @State algorithm: OtpAlgorithm = OtpAlgorithm.sha1;
  @State type: OtpType = OtpType.totp;
  @State period: string = '30';
  @State digits: string = '6';
  @State pickingBrand: boolean = false;
  @State brandId: string = '';
  @State brandSource: string = '';
  @State showAdvanced: boolean = false;
  @State tags: string[] = [];
  @State websites: string[] = [];
  @State websiteDraft: string = '';
  @State busy: boolean = false;

  editingCode: Code | undefined = undefined;
  existingTags: string[] = [];

  aboutToAppear(): void {
    const param = Router.currentParam() as CodeParam | undefined;
    if (param !== undefined && param.code !== undefined) {
      const code = param.code;
      this.editingCode = code;
      this.issuer = code.issuer;
      this.secret = code.secret;
      this.account = code.account;
      this.notes = code.note;
      this.algorithm = code.algorithm;
      this.type = code.type;
      this.period = code.period.toString();
      this.digits = code.digits.toString();
      this.tags = code.display.tags.slice();
      this.websites = code.display.websites.slice();
      this.brandId = code.display.iconID;
      this.brandSource = code.display.iconSrc;
    }
  }

  private addWebsite(): boolean {
    const host = websiteHost(this.websiteDraft);
    if (!host) { Toast.show(S.websiteBad()); return false; }
    if (!this.websites.includes(host)) { this.websites = this.websites.concat([host]); }
    this.websiteDraft = '';
    return true;
  }

  private async addTagFromForm(): Promise<void> {
    const entered: string = await (new TagInputLauncher()).prompt(this.tags);
    if (entered.length > 0 && !this.tags.includes(entered)) {
      this.tags = this.tags.concat([entered]);
    }
  }

  @Builder
  brandSheet() {
    BrandPicker({
      onChoose: (source: string, id: string) => {
        this.brandId = id;
        this.brandSource = source;
        this.pickingBrand = false;
      },
      onClose: () => { this.pickingBrand = false; },
    })
  }

  private isValidInteger(s: string): boolean {
    return /^[+-]?\d+$/.test(s);
  }

  private bottomInset(): number {
    return this.getUIContext().px2vp(this.bottomPx);
  }

  build() {
    Column() {
      PageHeader({
        title: S.importAccountPageTitle(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column() {
          // Identity preview & brand picker trigger
          Button({ type: ButtonType.Normal }) {
            Row({ space: 12 }) {
              BrandBadge({
                large: true,
                issuer: this.issuer,
                account: this.account,
                source: this.brandSource,
                brandId: this.brandId,
                trailingSpace: 0,
              })
              Column({ space: 2 }) {
                Text(this.issuer.trim().length > 0 ? this.issuer.trim() : S.brandIcon())
                  .fontSize(16)
                  .fontWeight(600)
                  .fontColor($r('app.color.text_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(S.setupBrandHint())
                  .fontSize(13)
                  .fontColor($r('app.color.text_secondary'))
                  .width('100%')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(15)
                .fontColor([$r('app.color.text_tertiary')])
            }
            .width('100%')
            .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })
          }
          .width('100%')
          .borderRadius(Radius.group)
          .clip(true)
          .backgroundColor($r('app.color.surface'))
          .onClick(() => { this.pickingBrand = true; })
          .bindSheet($$this.pickingBrand, this.brandSheet(), {
            height: SheetSize.LARGE,
            showClose: true,
            backgroundColor: $r('app.color.page'),
            title: { title: S.brandIcon() },
          })

          // Essential account fields
          SectionHeader({ title: S.setupBasicSection() })
          Column() {
            FormFieldLabel({ label: S.codeIssuerHint(), topMargin: 0 })
            TextInput({ text: this.issuer, placeholder: S.codeIssuerHint() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .maxLength(200)
              .enterKeyType(EnterKeyType.Next)
              .enabled(!this.busy)
              .onChange((v: string) => { this.issuer = v; })

            FormFieldLabel({ label: S.secret(), topMargin: 14 })
            TextInput({ text: this.secret, placeholder: S.secret() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Password)
              .enterKeyType(EnterKeyType.Next)
              .enabled(!this.busy)
              .onChange((v: string) => { this.secret = v; })

            FormFieldLabel({ label: S.account(), topMargin: 14 })
            TextInput({ text: this.account, placeholder: S.account() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .enterKeyType(EnterKeyType.Done)
              .enabled(!this.busy)
              .onChange((v: string) => { this.account = v; })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          // Notes, tags & linked websites
          SectionHeader({ title: S.setupOptionalSection() })
          Column() {
            FormFieldLabel({
              label: S.notes(),
              trailing: `${this.notes.length}/${MAX_NOTE_LENGTH}`,
              topMargin: 0,
            })
            TextArea({ text: this.notes, placeholder: S.notes() })
              .height(92)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .maxLength(MAX_NOTE_LENGTH)
              .enabled(!this.busy)
              .onChange((v: string) => { this.notes = v; })

            // Tags strip
            FormFieldLabel({ label: S.tags(), topMargin: 16 })
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.tags, (tag: string) => {
                Row({ space: 4 }) {
                  Text(tag)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.accent'))
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(11)
                    .fontColor([$r('app.color.accent')])
                }
                .padding({ left: 10, right: 8, top: 6, bottom: 6 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(14)
                .backgroundColor($r('app.color.accent_surface'))
                .onClick(() => {
                  this.tags = this.tags.filter((t: string) => t !== tag);
                })
              }, (tag: string) => tag)

              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(12)
                  .fontColor([$r('app.color.text_secondary')])
                Text(S.addTag())
                  .fontSize(13)
                  .fontColor($r('app.color.text_secondary'))
              }
              .padding({ left: 10, right: 12, top: 6, bottom: 6 })
              .margin({ bottom: 8 })
              .borderRadius(14)
              .backgroundColor($r('app.color.surface_secondary'))
              .onClick(() => { this.addTagFromForm(); })
            }
            .width('100%')

            // Linked websites
            if (this.type !== OtpType.hotp) {
              InsetDivider({ insetStart: 0, insetEnd: 0 })
                .margin({ top: 8 })
              FormFieldLabel({ label: S.websiteTitle(), topMargin: 14 })
              if (this.websites.length > 0) {
                Column({ space: 6 }) {
                  ForEach(this.websites, (host: string) => {
                    Row({ space: 8 }) {
                      SymbolGlyph($r('sys.symbol.link'))
                        .fontSize(14)
                        .fontColor([$r('app.color.text_secondary')])
                      Text(host)
                        .fontSize(14)
                        .fontColor($r('app.color.text_primary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      Button({ type: ButtonType.Normal }) {
                        SymbolGlyph($r('sys.symbol.xmark'))
                          .fontSize(14)
                          .fontColor([$r('app.color.danger')])
                      }
                      .width(34)
                      .height(34)
                      .borderRadius(10)
                      .backgroundColor($r('app.color.danger_surface'))
                      .accessibilityText(S.websiteRemove())
                      .onClick(() => {
                        this.websites = this.websites.filter((site: string) => site !== host);
                      })
                    }
                    .width('100%')
                    .padding({ left: 12, right: 6, top: 6, bottom: 6 })
                    .borderRadius(Radius.sm)
                    .backgroundColor($r('app.color.surface_secondary'))
                  }, (host: string) => host)
                }
                .width('100%')
                .margin({ bottom: 8 })
              }

              Row({ space: 8 }) {
                TextInput({ text: this.websiteDraft, placeholder: S.websiteHint() })
                  .height(44)
                  .borderRadius(Radius.control)
                  .backgroundColor($r('app.color.surface_secondary'))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .layoutWeight(1)
                  .maxLength(2048)
                  .enabled(!this.busy)
                  .onChange((value: string) => { this.websiteDraft = value; })
                  .onSubmit(() => { this.addWebsite(); })
                Button(S.websiteAdd(), { type: ButtonType.Normal })
                  .height(44)
                  .padding({ left: 14, right: 14 })
                  .borderRadius(Radius.control)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .backgroundColor($r('app.color.accent_surface'))
                  .fontColor($r('app.color.accent'))
                  .opacity(this.websiteDraft.trim().length > 0 ? 1 : 0.45)
                  .enabled(!!this.websiteDraft.trim() && !this.busy)
                  .onClick(() => { this.addWebsite(); })
              }
              .width('100%')

              Text(S.websiteDescription())
                .width('100%')
                .fontSize(12)
                .lineHeight(18)
                .fontColor($r('app.color.text_tertiary'))
                .margin({ top: 8 })
            }
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          // Progressive disclosure: advanced OTP parameters (only for new codes)
          if (this.editingCode === undefined) {
            Column() {
              Row({ space: 12 }) {
                Column({ space: 2 }) {
                  Text(S.advanced())
                    .fontSize(16)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                    .width('100%')
                  Text(S.setupAdvancedHint())
                    .fontSize(12)
                    .fontColor($r('app.color.text_secondary'))
                    .width('100%')
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                SymbolGlyph(this.showAdvanced ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                  .fontSize(16)
                  .fontColor([$r('app.color.text_tertiary')])
              }
              .width('100%')
              .padding(Space.md)
              .onClick(() => {
                this.getUIContext().animateTo({ duration: Motion.standard, curve: Curve.EaseOut }, () => {
                  this.showAdvanced = !this.showAdvanced;
                });
              })

              if (this.showAdvanced) {
                Column() {
                  InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
                  Column() {
                    FormFieldLabel({ label: S.type(), topMargin: 12 })
                    Row({ space: 6 }) {
                      SegmentChoice({
                        label: 'TOTP',
                        selected: this.type === OtpType.totp,
                        onSelect: () => { this.type = OtpType.totp; },
                      }).layoutWeight(1)
                      SegmentChoice({
                        label: 'HOTP',
                        selected: this.type === OtpType.hotp,
                        onSelect: () => { this.type = OtpType.hotp; },
                      }).layoutWeight(1)
                      SegmentChoice({
                        label: 'STEAM',
                        selected: this.type === OtpType.steam,
                        onSelect: () => { this.type = OtpType.steam; },
                      }).layoutWeight(1)
                    }
                    .width('100%')
                    .padding(3)
                    .borderRadius(Radius.control)
                    .backgroundColor($r('app.color.surface_secondary'))

                    FormFieldLabel({ label: S.algorithm(), topMargin: 14 })
                    Row({ space: 6 }) {
                      SegmentChoice({
                        label: 'SHA1',
                        selected: this.algorithm === OtpAlgorithm.sha1,
                        onSelect: () => { this.algorithm = OtpAlgorithm.sha1; },
                      }).layoutWeight(1)
                      SegmentChoice({
                        label: 'SHA256',
                        selected: this.algorithm === OtpAlgorithm.sha256,
                        onSelect: () => { this.algorithm = OtpAlgorithm.sha256; },
                      }).layoutWeight(1)
                      SegmentChoice({
                        label: 'SHA512',
                        selected: this.algorithm === OtpAlgorithm.sha512,
                        onSelect: () => { this.algorithm = OtpAlgorithm.sha512; },
                      }).layoutWeight(1)
                    }
                    .width('100%')
                    .padding(3)
                    .borderRadius(Radius.control)
                    .backgroundColor($r('app.color.surface_secondary'))

                    Row({ space: 12 }) {
                      Column() {
                        FormFieldLabel({ label: S.period(), topMargin: 14 })
                        TextInput({ text: this.period })
                          .height(44)
                          .borderRadius(Radius.control)
                          .backgroundColor($r('app.color.surface_secondary'))
                          .fontColor($r('app.color.text_primary'))
                          .type(InputType.Number)
                          .onChange((v: string) => { this.period = v; })
                      }
                      .layoutWeight(1)

                      Column() {
                        FormFieldLabel({ label: S.digits(), topMargin: 14 })
                        TextInput({ text: this.digits })
                          .height(44)
                          .borderRadius(Radius.control)
                          .backgroundColor($r('app.color.surface_secondary'))
                          .fontColor($r('app.color.text_primary'))
                          .type(InputType.Number)
                          .onChange((v: string) => { this.digits = v; })
                      }
                      .layoutWeight(1)
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding({ left: Space.md, right: Space.md, bottom: Space.md })
                }
              }
            }
            .width('100%')
            .margin({ top: Space.md })
            .borderRadius(Radius.group)
            .backgroundColor($r('app.color.surface'))
            .clip(true)
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
        .padding({ left: LayoutMetrics.pageGutter, right: LayoutMetrics.pageGutter, top: Space.xs, bottom: Space.xl })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)

      // Grounded bottom Save dock
      Column() {
        BusyButton({
          label: S.save(),
          busy: this.busy,
          onAction: () => { this.validateAndSave(); },
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
      .padding({
        left: LayoutMetrics.pageGutter,
        right: LayoutMetrics.pageGutter,
        top: Space.sm,
        bottom: Space.md + this.bottomInset(),
      })
      .backgroundColor($r('app.color.page'))
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.page'))
  }

  /** Upstream _validateAndSave rules (errors exact). */
  private async validateAndSave(): Promise<void> {
    if (this.secret.trim().length === 0) {
      this.incorrectDetails(S.secretCanNotBeEmpty());
      return;
    }
    if (this.issuer.trim().length === 0 && this.account.trim().length === 0) {
      this.incorrectDetails(S.bothIssuerAndAccountCanNotBeEmpty());
      return;
    }
    let digits: number = this.editingCode !== undefined ? this.editingCode.digits : 0;
    let period: number = this.editingCode !== undefined ? this.editingCode.period : 0;
    if (this.editingCode === undefined) {
      if (this.digits.trim().length === 0) {
        this.incorrectDetails('Digits cannot be empty');
        return;
      }
      if (!this.isValidInteger(this.digits)) {
        this.incorrectDetails('Digits is not an integer');
        return;
      }
      digits = parseInt(this.digits, 10);
      if (digits < MIN_DIGITS || digits > MAX_DIGITS) {
        this.incorrectDetails('Digits must be between 1 and 10');
        return;
      }
      if (this.period.trim().length === 0) {
        this.incorrectDetails('Period cannot be empty');
        return;
      }
      if (!this.isValidInteger(this.period)) {
        this.incorrectDetails('Period is not an integer');
        return;
      }
      period = parseInt(this.period, 10);
      if (period < MIN_PERIOD || period > MAX_PERIOD) {
        this.incorrectDetails('Period must be between 10 and 60 seconds');
        return;
      }
    }
    if (this.notes.length > MAX_NOTE_LENGTH) {
      Toast.show(S.notesLengthLimit(MAX_NOTE_LENGTH));
      return;
    }

    let codeType: OtpType = this.type;
    let codeDigits: number = digits;
    const issuerLower: string = this.issuer.toLowerCase();
    if (issuerLower === 'steam' || issuerLower.includes('steampowered.com')) {
      codeType = OtpType.steam;
      codeDigits = Code.steamDigits;
    }

    if (this.editingCode !== undefined && this.editingCode.secret !== this.secret.trim()) {
      const ok = await ConfirmDialog.show(S.warning(), S.confirmUpdatingkey(), S.yes());
      if (!ok) {
        return;
      }
    }

    let newCode: Code;
    if (this.editingCode !== undefined) {
      const display = this.editingCode.display.copyWith(undefined, undefined, undefined, undefined,
        this.tags, this.notes.trim());
      newCode = this.editingCode.copyWith(this.account.trim(), this.issuer.trim(), undefined,
        undefined, this.secret.trim(), undefined, undefined, undefined, display);
    } else {
      const display = new CodeDisplay();
      display.tags = this.tags;
      display.note = this.notes.trim();
      newCode = Code.fromAccountAndSecret(codeType, this.account.trim(), this.issuer.trim(),
        this.secret.trim(), display, codeDigits, this.algorithm, period);
    }

    if (this.type !== OtpType.hotp && this.websiteDraft.trim() && !this.addWebsite()) { return; }
    newCode.display.websites = this.websites.slice();
    newCode.display.iconID = this.brandId;
    newCode.display.iconSrc = this.brandSource;
    try {
      await getOTP(newCode);
    } catch (e) {
      this.incorrectDetails(S.incorrectDetails());
      return;
    }
    this.busy = true;
    try {
      await CodeStore.instance.addCode(newCode, true);
      Router.back();
    } finally {
      this.busy = false;
    }
  }

  private incorrectDetails(message: string): void {
    promptAction.showDialog({
      title: S.incorrectDetails(),
      message: `${message}\n\n${S.pleaseVerifyDetails()}`,
      buttons: [{ text: S.ok(), color: $r('app.color.accent') }],
    });
  }
}

@Component
struct SegmentChoice {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  onSelect: () => void = () => {};

  build() {
    Button(this.label, { type: ButtonType.Normal })
      .height(34)
      .borderRadius(9)
      .fontSize(13)
      .fontWeight(this.selected ? 600 : FontWeight.Regular)
      .fontColor(this.selected ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
      .backgroundColor(this.selected ? $r('app.color.surface') : Color.Transparent)
      .onClick(() => { this.onSelect(); })
  }
}
