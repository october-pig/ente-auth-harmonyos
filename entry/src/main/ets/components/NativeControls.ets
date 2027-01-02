import { S } from '../app/AppStrings';
import { LayoutMetrics, Motion, Radius, Space, TypeScale } from '../theme/DesignTokens';

/** Shared, labelled 44-48 vp circular icon action with subtle native press state. */
@Component
export struct IconAction {
  @Prop symbol: Resource = $r('sys.symbol.chevron_left');
  @Prop label: string = '';
  @Prop actionEnabled: boolean = true;
  @Prop iconColor: ResourceColor = $r('app.color.text_primary');
  @Prop tonal: boolean = false;
  onAction: () => void = () => {};

  build() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(this.symbol)
        .fontSize(20)
        .fontColor([this.actionEnabled ? this.iconColor : $r('app.color.text_tertiary')])
    }
    .width(LayoutMetrics.iconHitTarget)
    .height(LayoutMetrics.iconHitTarget)
    .borderRadius(22)
    .clip(true)
    .backgroundColor(this.tonal ? $r('app.color.surface_secondary') : Color.Transparent)
    .accessibilityText(this.label)
    .enabled(this.actionEnabled)
    .stateEffect(true)
    .onClick(() => { this.onAction(); })
  }
}

/**
 * Consistent top navigation bar for all pushed non-HDS-title destinations.
 * Always reserves system status-bar inset so titles never collide with the clock
 * or cutout on edge-to-edge full-screen windows.
 */
@Component
export struct PageHeader {
  @StorageProp('uiStatusTopPx') statusTopPx: number = 0;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop backEnabled: boolean = true;
  @Prop showBack: boolean = true;
  onBack: () => void = () => {};

  private topInset(): number {
    return this.getUIContext().px2vp(this.statusTopPx);
  }

  build() {
    Row({ space: Space.xs }) {
      if (this.showBack) {
        IconAction({
          symbol: $r('sys.symbol.chevron_left'),
          label: S.back(),
          actionEnabled: this.backEnabled,
          tonal: true,
          onAction: this.onBack,
        })
      }
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(TypeScale.pageTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(TypeScale.caption)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .padding({ left: this.showBack ? 4 : 6 })
    }
    .width('100%')
    .constraintSize({ minHeight: LayoutMetrics.headerHeight + this.topInset() })
    .padding({
      top: this.topInset() + 6,
      bottom: 6,
      left: Space.md,
      right: Space.md,
    })
    .alignItems(VerticalAlign.Center)
  }
}

/** Primary action CTA with integrated loading state and restrained HarmonyOS geometry. */
@Component
export struct BusyButton {
  @Prop label: string = '';
  @Prop busy: boolean = false;
  @Prop buttonEnabled: boolean = true;
  @Prop destructive: boolean = false;
  onAction: () => void = () => {};

  private isInteractive(): boolean {
    return !this.busy && this.buttonEnabled;
  }

  build() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 8 }) {
        if (this.busy) {
          LoadingProgress()
            .width(20)
            .height(20)
            .color($r('app.color.on_accent'))
        }
        Text(this.busy ? S.pleaseWait() : this.label)
          .fontSize(TypeScale.body)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.on_accent'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .padding({ left: Space.md, right: Space.md })
    }
    .width('100%')
    .height(LayoutMetrics.buttonHeight)
    .borderRadius(Radius.button)
    .clip(true)
    .backgroundColor(this.destructive ? $r('app.color.danger') : $r('app.color.accent_fill'))
    .opacity(this.isInteractive() ? 1 : 0.45)
    .enabled(this.isInteractive())
    .accessibilityText(this.busy ? S.pleaseWait() : this.label)
    .animation({ duration: Motion.quick, curve: Curve.EaseOut })
    .onClick(() => {
      if (this.isInteractive()) {
        this.onAction();
      }
    })
  }
}

/** Tonal secondary CTA matching the exact rhythm of BusyButton without competing with it. */
@Component
export struct SecondaryButton {
  @Prop label: string = '';
  @Prop buttonEnabled: boolean = true;
  @Prop destructive: boolean = false;
  @Prop elevated: boolean = false;
  onAction: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Text(this.label)
        .fontSize(TypeScale.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.destructive ? $r('app.color.danger') : $r('app.color.text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(LayoutMetrics.buttonHeight)
    .borderRadius(Radius.button)
    .clip(true)
    .backgroundColor(this.destructive
      ? $r('app.color.danger_surface')
      : (this.elevated ? $r('app.color.surface') : $r('app.color.surface_secondary')))
    .opacity(this.buttonEnabled ? 1 : 0.45)
    .enabled(this.buttonEnabled)
    .accessibilityText(this.label)
    .onClick(() => {
      if (this.buttonEnabled) {
        this.onAction();
      }
    })
  }
}

/** Low-emphasis text action preserving a full 44-48 vp touch target. */
@Component
export struct GhostActionButton {
  @Prop label: string = '';
  @Prop buttonEnabled: boolean = true;
  @Prop destructive: boolean = false;
  onAction: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Text(this.label)
        .fontSize(TypeScale.subhead)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.destructive ? $r('app.color.danger') : $r('app.color.accent'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(44)
    .borderRadius(Radius.control)
    .backgroundColor(Color.Transparent)
    .opacity(this.buttonEnabled ? 1 : 0.45)
    .enabled(this.buttonEnabled)
    .accessibilityText(this.label)
    .onClick(() => {
      if (this.buttonEnabled) {
        this.onAction();
      }
    })
  }
}

/** Subtle section label aligned to HarmonyOS native grouped lists. */
@Component
export struct SectionHeader {
  @Prop title: string = '';
  @Prop topPadding: number = 18;

  build() {
    Text(this.title)
      .fontSize(TypeScale.sectionTitle)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
      .padding({ left: Space.md, right: Space.md, top: this.topPadding, bottom: Space.xs })
  }
}

/** Crisp hairline divider used between rows inside a single grouped surface. */
@Component
export struct InsetDivider {
  @Prop insetStart: number = 16;
  @Prop insetEnd: number = 16;

  build() {
    Divider()
      .strokeWidth(LayoutMetrics.dividerStroke)
      .color($r('app.color.divider'))
      .margin({ left: this.insetStart, right: this.insetEnd })
  }
}

/** Quiet form field label positioned directly above an input control. */
@Component
export struct FormFieldLabel {
  @Prop label: string = '';
  @Prop trailing: string = '';
  @Prop topMargin: number = 14;

  build() {
    Row() {
      Text(this.label)
        .fontSize(TypeScale.caption)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_secondary'))
        .layoutWeight(1)
      if (this.trailing.length > 0) {
        Text(this.trailing)
          .fontSize(TypeScale.micro)
          .fontColor($r('app.color.text_tertiary'))
          .fontFeature('"tnum" 1')
      }
    }
    .width('100%')
    .margin({ top: this.topMargin, bottom: 6 })
  }
}

/**
 * Semantic inline callout banner for warnings, offline notices, and security hints.
 * tone: 'info' | 'warning' | 'danger' | 'success'
 */
@Component
export struct CalloutBanner {
  @Prop message: string = '';
  @Prop tone: string = 'info';
  @Prop symbol: Resource = $r('sys.symbol.info_circle');

  private bgColor(): Resource {
    if (this.tone === 'danger') { return $r('app.color.danger_surface'); }
    if (this.tone === 'warning') { return $r('app.color.warning_surface'); }
    if (this.tone === 'success') { return $r('app.color.success_surface'); }
    return $r('app.color.accent_surface');
  }

  private fgColor(): Resource {
    if (this.tone === 'danger') { return $r('app.color.danger'); }
    if (this.tone === 'warning') { return $r('app.color.warning'); }
    if (this.tone === 'success') { return $r('app.color.success'); }
    return $r('app.color.accent');
  }

  build() {
    Row({ space: 10 }) {
      SymbolGlyph(this.symbol)
        .fontSize(18)
        .fontColor([this.fgColor()])
        .margin({ top: 1 })
      Text(this.message)
        .fontSize(TypeScale.caption)
        .lineHeight(19)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .borderRadius(Radius.banner)
    .backgroundColor(this.bgColor())
  }
}

/**
 * Structured, numbered BIP39 24-word recovery phrase display.
 * Presents words in strict left-to-right numbered order with tabular indices.
 */
@Component
export struct MnemonicGrid {
  @Prop phrase: string = '';

  private words(): string[] {
    const trimmed: string = this.phrase.trim();
    if (trimmed.length === 0) {
      return [];
    }
    return trimmed.split(/\s+/);
  }

  private indexLabel(idx: number): string {
    const num: number = idx + 1;
    return num < 10 ? `0${num}` : `${num}`;
  }

  build() {
    Column() {
      // Measure the usable grid width after the page and card insets.
      // Reserve at least 120 vp per word, allowing taller rows at large font sizes.
      GridRow({
        columns: { xs: 1, sm: 2, md: 3, lg: 4, xl: 4, xxl: 4 },
        breakpoints: {
          reference: BreakpointsReference.ComponentSize,
          value: ['248vp', '376vp', '504vp'],
        },
        gutter: { x: 8, y: 8 },
      }) {
        ForEach(this.words(), (word: string, index: number) => {
          GridCol() {
            Row({ space: 6 }) {
              Text(this.indexLabel(index))
                .fontSize(TypeScale.micro)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_tertiary'))
                .fontFeature('"tnum" 1')
                .constraintSize({ minWidth: 18 })
              Text(word)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
                .wordBreak(WordBreak.BREAK_WORD)
                .layoutWeight(1)
            }
            .width('100%')
            .constraintSize({ minHeight: 38 })
            .padding({ left: 10, right: 8, top: 6, bottom: 6 })
            .borderRadius(Radius.sm)
            .backgroundColor($r('app.color.surface_secondary'))
            .alignItems(VerticalAlign.Center)
          }
        }, (word: string, index: number) => `${index}_${word}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding(12)
    .borderRadius(Radius.group)
    .backgroundColor($r('app.color.surface'))
  }
}

/** Quiet, balanced empty / status placeholder without decorative bloat. */
@Component
export struct EmptyStateView {
  @Prop symbol: Resource = $r('sys.symbol.lock_shield');
  @Prop title: string = '';
  @Prop message: string = '';
  @Prop accentTone: boolean = false;

  build() {
    Column({ space: 10 }) {
      Stack() {
        SymbolGlyph(this.symbol)
          .fontSize(28)
          .fontColor([this.accentTone ? $r('app.color.accent') : $r('app.color.text_secondary')])
      }
      .width(60)
      .height(60)
      .borderRadius(18)
      .backgroundColor(this.accentTone ? $r('app.color.accent_surface') : $r('app.color.surface_secondary'))
      .margin({ bottom: 4 })

      if (this.title.length > 0) {
        Text(this.title)
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .textAlign(TextAlign.Center)
      }
      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(14)
          .lineHeight(20)
          .fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)
          .constraintSize({ maxWidth: 320 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: Space.xl, right: Space.xl, top: Space.xxl, bottom: Space.lg })
  }
}

/** Reusable password strength meter wired to estimatePasswordStrength (0..1). */
@Component
export struct PasswordStrengthBar {
  @Prop strength: number = 0;
  @Prop visible: boolean = false;

  private barColor(): Resource {
    if (this.strength >= 0.72) { return $r('app.color.success'); }
    if (this.strength > 0.4) { return $r('app.color.warning'); }
    return $r('app.color.danger');
  }

  private labelText(): string {
    if (this.strength >= 0.72) { return S.passwordStrengthStrong(); }
    if (this.strength > 0.4) { return S.passwordStrengthFair(); }
    return S.passwordStrengthWeak();
  }

  build() {
    if (this.visible) {
      Row({ space: 10 }) {
        Progress({ value: Math.max(8, Math.round(this.strength * 100)), total: 100, type: ProgressType.Linear })
          .color(this.barColor())
          .backgroundColor($r('app.color.surface_secondary'))
          .style({ strokeWidth: 4, enableSmoothEffect: true })
          .layoutWeight(1)
        Text(this.labelText())
          .fontSize(TypeScale.micro)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.barColor())
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: 6 })
    }
  }
}
