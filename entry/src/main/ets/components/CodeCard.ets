import { common } from '@kit.AbilityKit';
/**
 * CodeCard — refined native HarmonyOS authenticator row:
 *  - single 500 ms timer per card drives both OTP boundary refresh and
 *    smooth circular countdown ring + tabular remaining seconds;
 *  - zero horizontal digit jitter via OpenType tabular figures (`tnum`);
 *  - amber expiry cue in the final 5 seconds; subtle inline copied badge;
 *  - tap copies current OTP; double-tap reveals masked code for 8 seconds;
 *    long-press enters multi-select mode.
 */
import { promptAction } from '@kit.ArkUI';
import { BrandBadge } from './BrandIcon';
import { InsetDivider } from './NativeControls';
import { Code } from '../models/Code';
import { OtpAlgorithm, OtpType } from '../otp/OtpTypes';
import { getOTP, getNextTotp, millisecondsSinceEpoch } from '../otp/TotpUtil';
import { Clipboard } from '../utils/Clipboard';
import { S } from '../app/AppStrings';
import { Motion, Radius, Space, TypeScale } from '../theme/DesignTokens';

const TICK_MS: number = 500;
const EXPIRING_SECONDS: number = 5;

@Component
export struct CodeCard {
  @Prop code: Code = new Code('', '', 6, 30, '', OtpAlgorithm.sha1, OtpType.totp, 0, '');
  @Prop isSelectionMode: boolean = false;
  @Prop isSelected: boolean = false;
  /**
   * `@Watch` is required here, not decorative.
   * Re-applies masking immediately without waiting for the next TOTP window.
   */
  @Prop @Watch('onHideCodesChanged') hideCodes: boolean = false;
  @Prop accountConfigured: boolean = false;
  @Prop largeIcons: boolean = false;
  @Prop index: number = 0;
  @Prop isLast: boolean = true;

  onLongPressAction: () => void = () => {
  };
  /** Optional metadata-update hook (tapCount/lastUsedAt) mirroring upstream. */
  onCopied: (() => void) | undefined = undefined;

  @State currentCode: string = '';
  @State nextCode: string = '';
  @State errorText: string = '';
  @State progress: number = 1.0;
  @State remainingSec: number = 30;
  @State copiedFlash: boolean = false;
  @State temporarilyRevealed: boolean = false;
  @StorageProp('appInBackground') @Watch('onHideCodesChanged') inBackground: boolean = false;
  private maskOverride: boolean = false;
  private revealTimer: number | undefined = undefined;
  private copyFlashTimer: number | undefined = undefined;

  private codeTimeStep: number = -1;
  private lastRefreshTime: number = 0;
  /** Raw (unformatted) values, so masking can be re-applied without recomputing. */
  private rawCurrent: string = '';
  private rawNext: string = '';
  private tickTimer: number | undefined = undefined;
  private codePeriod: number = 30;

  @StorageProp('compactMode') compact: boolean = false;

  aboutToAppear(): void {
    this.codePeriod = this.code.period > 0 ? this.code.period : 30;
    this.scheduleTimers();
  }

  aboutToDisappear(): void {
    if (this.revealTimer !== undefined) { clearTimeout(this.revealTimer); this.revealTimer = undefined; }
    if (this.copyFlashTimer !== undefined) { clearTimeout(this.copyFlashTimer); this.copyFlashTimer = undefined; }
    this.maskOverride = false;
    this.temporarilyRevealed = false;
    if (this.tickTimer !== undefined) {
      clearInterval(this.tickTimer);
      this.tickTimer = undefined;
    }
  }

  private scheduleTimers(): void {
    this.tick();
    this.tickTimer = setInterval(() => {
      this.tick();
    }, TICK_MS);
  }

  private tick(): void {
    this.refreshCode();
    if (this.isTOTPCompatible()) {
      this.refreshBar();
    }
  }

  private refreshCode(): void {
    const epochSeconds: number = Math.floor(millisecondsSinceEpoch() / 1000);
    let newStep: number;
    if (this.code.type === OtpType.hotp) {
      newStep = this.code.counter;
    } else {
      newStep = Math.floor(epochSeconds / this.codePeriod);
    }
    if (this.codeTimeStep !== newStep || epochSeconds - this.lastRefreshTime > this.codePeriod) {
      this.codeTimeStep = newStep;
      this.lastRefreshTime = epochSeconds;
      this.computeCodes();
    }
  }

  private async computeCodes(): Promise<void> {
    try {
      const value: string = await getOTP(this.code);
      this.rawCurrent = value;
      this.currentCode = this.formatCode(value);
      if (this.code.type === OtpType.totp || this.code.type === OtpType.steam) {
        const next: string = await getNextTotp(this.code);
        this.rawNext = next;
        this.nextCode = this.formatCode(next);
      } else {
        this.rawNext = '';
        this.nextCode = '';
      }
      this.errorText = '';
    } catch (e) {
      this.rawCurrent = '';
      this.rawNext = '';
      this.errorText = S.error();
      this.currentCode = S.error();
      this.nextCode = '';
    }
  }

  /**
   * Re-apply masking to the ALREADY COMPUTED values, without waiting for the next
   * TOTP window. Called by `@Watch` when `hideCodes` changes.
   */
  private onHideCodesChanged(): void {
    if (this.revealTimer !== undefined) { clearTimeout(this.revealTimer); this.revealTimer = undefined; }
    this.maskOverride = false;
    this.temporarilyRevealed = false;
    this.refreshMask();
  }

  private toggleMask(): void {
    if (this.inBackground || this.isSelectionMode) { return; }
    if (this.maskOverride) { this.onHideCodesChanged(); return; }
    this.maskOverride = true;
    this.temporarilyRevealed = this.hideCodes;
    this.refreshMask();
    if (this.hideCodes) {
      this.revealTimer = setTimeout(() => { this.onHideCodesChanged(); }, 8000);
    }
  }

  private refreshMask(): void {
    if (this.rawCurrent.length > 0) {
      this.currentCode = this.formatCode(this.rawCurrent);
    }
    if (this.rawNext.length > 0) {
      this.nextCode = this.formatCode(this.rawNext);
    }
  }

  private refreshBar(): void {
    const periodMs: number = this.codePeriod * 1000;
    const elapsed: number = millisecondsSinceEpoch() % periodMs;
    const remainingMs: number = periodMs - elapsed;
    let p: number = remainingMs / periodMs;
    if (p < 0) {
      p = 0;
    }
    const sec: number = Math.max(1, Math.ceil(remainingMs / 1000));
    if (sec !== this.remainingSec) {
      this.remainingSec = sec;
    }
    this.progress = p;
  }

  /** Upstream digit grouping + masking. */
  private formatCode(value: string): string {
    let code: string = value;
    if (this.inBackground || this.hideCodes !== this.maskOverride) {
      code = code.replace(/\S/g, '•');
    }
    const len: number = code.length;
    if (len === 6) {
      return `${code.substring(0, 3)} ${code.substring(3, 6)}`;
    } else if (len === 7) {
      return `${code.substring(0, 3)} ${code.substring(3, 4)} ${code.substring(4, 7)}`;
    } else if (len === 8) {
      return `${code.substring(0, 3)} ${code.substring(3, 5)} ${code.substring(5, 8)}`;
    } else if (len === 9) {
      return `${code.substring(0, 3)} ${code.substring(3, 6)} ${code.substring(6, 9)}`;
    }
    return code;
  }

  private codeText(): string {
    return this.currentCode;
  }

  private isTOTPCompatible(): boolean {
    return this.code.type === OtpType.totp || this.code.type === OtpType.steam;
  }

  private showSyncIcon(): boolean {
    return this.accountConfigured && this.code.hasSynced === false && !this.code.hasError;
  }

  private isExpiringSoon(): boolean {
    return this.isTOTPCompatible() && this.remainingSec <= EXPIRING_SECONDS;
  }

  private isMaskedNow(): boolean {
    return this.inBackground || (this.hideCodes !== this.maskOverride);
  }

  private otpColor(): Resource {
    if (this.errorText !== '') { return $r('app.color.danger'); }
    if (this.copiedFlash) { return $r('app.color.success'); }
    if (this.isExpiringSoon() && !this.isMaskedNow()) { return $r('app.color.warning'); }
    return $r('app.color.text_primary');
  }

  private ringSize(): number {
    return this.compact ? 28 : 34;
  }

  private dividerIndent(): number {
    return (this.largeIcons ? 46 : 38) + 12 + Space.md;
  }

  private primaryLabel(): string {
    if (this.code.issuer.length > 0) {
      return this.code.issuer;
    }
    if (this.code.account.length > 0) {
      return this.code.account;
    }
    return ' ';
  }

  private secondaryLabel(): string {
    if (this.code.issuer.length > 0 && this.code.account.length > 0) {
      return this.code.account;
    }
    return '';
  }

  build() {
    Column() {
      Row() {
        // Left: unified brand / monogram emblem
        BrandBadge({
          large: this.largeIcons,
          issuer: this.code.issuer,
          account: this.code.account,
          source: this.code.display.iconSrc,
          brandId: this.code.display.iconID,
          trailingSpace: 12,
        })

        // Middle: identity + primary OTP code
        Column() {
          Row({ space: 6 }) {
            Text(this.primaryLabel())
              .fontSize(this.compact ? 14 : 15)
              .fontWeight(600)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '82%' })

            if (this.code.isPinned) {
              SymbolGlyph($r('sys.symbol.pin_fill'))
                .fontSize(12)
                .fontColor([$r('app.color.accent')])
                .accessibilityText(S.pinnedCode())
            }
            if (this.showSyncIcon()) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(12)
                .fontColor([$r('app.color.warning')])
                .accessibilityText(S.pendingSync())
            }
            if (this.code.type === OtpType.hotp) {
              Text(S.hotpBadge())
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_secondary'))
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6)
                .backgroundColor($r('app.color.surface_secondary'))
            }
            if (this.temporarilyRevealed && !this.inBackground) {
              SymbolGlyph($r('sys.symbol.eye'))
                .fontSize(12)
                .fontColor([$r('app.color.accent')])
                .accessibilityText(S.temporaryRevealed())
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.secondaryLabel().length > 0) {
            Text(this.secondaryLabel())
              .fontSize(this.compact ? 12 : 13)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .margin({ top: 1 })
          }

          Row({ space: 8 }) {
            Text(this.codeText().length > 0 ? this.codeText() : ' ')
              .fontSize(this.compact ? TypeScale.otpCompact : TypeScale.otp)
              .minFontSize(19)
              .maxFontSize(this.compact ? TypeScale.otpCompact : TypeScale.otp)
              .maxLines(1)
              .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
              .fontWeight(FontWeight.Bold)
              .fontFeature('"tnum" 1')
              .fontColor(this.otpColor())
              .letterSpacing(1.2)
              .animation({ duration: Motion.quick, curve: Curve.EaseOut })

            if (this.copiedFlash) {
              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(11)
                  .fontColor([$r('app.color.success')])
                Text(S.copiedShort())
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.success'))
              }
              .padding({ left: 7, right: 8, top: 3, bottom: 3 })
              .borderRadius(Radius.pill)
              .backgroundColor($r('app.color.success_surface'))
              .transition(TransitionEffect.OPACITY.animation({ duration: Motion.quick }))
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .margin({ top: this.compact ? 3 : 5 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        // Right: selection state OR countdown ring + next code preview
        Column({ space: this.compact ? 0 : 5 }) {
          if (this.isSelectionMode) {
            SymbolGlyph(this.isSelected
              ? $r('sys.symbol.checkmark_circle_fill')
              : $r('sys.symbol.circle'))
              .fontSize(24)
              .fontColor([this.isSelected ? $r('app.color.accent') : $r('app.color.text_tertiary')])
          } else if (this.isTOTPCompatible()) {
            Stack({ alignContent: Alignment.Center }) {
              Progress({ value: this.progress * 100, total: 100, type: ProgressType.Ring })
                .width(this.ringSize())
                .height(this.ringSize())
                .color(this.isExpiringSoon() ? $r('app.color.warning') : $r('app.color.accent'))
                .backgroundColor($r('app.color.surface_secondary'))
                .style({ strokeWidth: 2.5, enableSmoothEffect: true })
              Text(this.remainingSec.toString())
                .fontSize(this.compact ? 10 : 11)
                .fontWeight(600)
                .fontFeature('"tnum" 1')
                .fontColor(this.isExpiringSoon() ? $r('app.color.warning') : $r('app.color.text_secondary'))
            }
            .width(this.ringSize())
            .height(this.ringSize())

            if (this.nextCode !== '') {
              Column({ space: 1 }) {
                Text(S.nextTotpTitle())
                  .fontSize(10)
                  .fontColor($r('app.color.text_tertiary'))
                Text(this.nextCode)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontFeature('"tnum" 1')
                  .fontColor($r('app.color.text_secondary'))
              }
              .alignItems(HorizontalAlign.End)
              .constraintSize({ minWidth: 48, minHeight: this.compact ? 32 : 40 })
              .justifyContent(FlexAlign.Center)
              .padding({ left: 6, right: 2, top: 2, bottom: 2 })
              .borderRadius(Radius.xs)
              .onClick(() => {
                this.copyNext();
              })
            }
          }
        }
        .alignItems(HorizontalAlign.End)
        .justifyContent(this.isSelectionMode || this.compact ? FlexAlign.Center : FlexAlign.SpaceBetween)
        .margin({ left: Space.sm })
      }
      .width('100%')
      .alignItems(this.compact ? VerticalAlign.Center : VerticalAlign.Top)
      .padding({
        left: Space.md,
        right: Space.md,
        top: this.compact ? 9 : 12,
        bottom: this.compact ? 9 : 12,
      })

      if (!this.isLast) {
        InsetDivider({ insetStart: this.dividerIndent(), insetEnd: Space.md })
      }
    }
    .width('100%')
    .backgroundColor(this.isSelected ? $r('app.color.accent_surface') : Color.Transparent)
    .animation({ duration: Motion.quick, curve: Curve.EaseOut })
    // Resolve double-tap before single-tap copy (copy may minimize the app).
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        TapGesture({ count: 2 }).onAction(() => { this.toggleMask(); }),
        LongPressGesture().onAction(() => { this.onLongPressAction(); }),
        TapGesture({ count: 1 }).onAction(() => {
          if (this.isSelectionMode) { this.onLongPressAction(); }
          else { this.copyCurrent(); }
        })
      )
    )
  }

  private triggerCopiedFlash(): void {
    if (this.copyFlashTimer !== undefined) {
      clearTimeout(this.copyFlashTimer);
    }
    this.copiedFlash = true;
    this.copyFlashTimer = setTimeout(() => {
      this.copiedFlash = false;
      this.copyFlashTimer = undefined;
    }, 1500);
  }

  private async copyCurrent(): Promise<void> {
    try {
      const value: string = await getOTP(this.code);
      await Clipboard.copyCode(value, getContext(this) as common.UIAbilityContext);
      if (this.onCopied !== undefined) { this.onCopied(); }
      this.triggerCopiedFlash();
      promptAction.showToast({ message: S.copiedToClipboard() });
    } catch (e) {
    }
  }

  private async copyNext(): Promise<void> {
    try {
      const value: string = await getNextTotp(this.code);
      await Clipboard.copyCode(value, getContext(this) as common.UIAbilityContext);
      // The inline flash sits beside the current code. Only show the
      // next-code toast here so the two values cannot be mistaken.
      this.copiedFlash = false;
      promptAction.showToast({ message: S.copiedNextToClipboard() });
    } catch (e) {
    }
  }
}
