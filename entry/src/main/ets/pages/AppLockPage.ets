import { AppLock, LockMode } from '../services/AppLock';
import {
  BusyButton,
  FormFieldLabel,
  InsetDivider,
  PageHeader,
  SectionHeader,
} from '../components/NativeControls';
import { Router } from './Router';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import { LayoutMetrics, Radius, Space, TypeScale } from '../theme/DesignTokens';

const LOCK_MODES: LockMode[] = ['off', 'device', 'pin', 'password'];
const LOCK_TIMEOUTS: number[] = [0, 30, 60, 300];

@Component
export struct AppLockPage {
  @StorageProp('uiStatusTopPx') statusTopPx: number = 0;
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @Prop settings: boolean = false;
  @State mode: LockMode = AppLock.mode();
  @State timeout: number = AppLock.timeout();
  @State current: string = '';
  @State secret: string = '';
  @State confirmation: string = '';
  @State busy: boolean = false;

  private label(mode: LockMode): string {
    if (mode === 'device') { return S.deviceAuthentication(); }
    if (mode === 'password') { return S.password(); }
    return mode === 'pin' ? S.lockPin() : S.lockOff();
  }

  private timeoutLabel(sec: number): string {
    return sec === 0 ? S.lockImmediately() : S.lockSeconds(sec);
  }

  private async submit(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try {
      if (this.settings) {
        if ((this.mode === 'password' || this.mode === 'pin') && this.confirmation !== this.secret) {
          Toast.show(S.passwordsDoNotMatch()); return;
        }
        await AppLock.configure(this.mode, this.timeout, this.secret, this.current);
        Router.back();
      } else if (!await AppLock.unlock(this.current)) { Toast.show(S.lockFailed()); }
    } catch (_error) { Toast.show(S.lockFailed()); }
    finally { this.current = ''; this.confirmation = ''; this.secret = ''; this.busy = false; }
  }

  build() {
    if (!this.settings) {
      // Dedicated full-screen unlock surface
      Column() {
        Column({ space: 12 }) {
          Image($r('app.media.ente_auth'))
            .width(68)
            .height(68)
            .borderRadius(18)
            .shadow({ radius: 16, color: '#1F000000', offsetY: 4 })
            .margin({ bottom: 4 })
          Text(S.appLock())
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text(S.appLockUnlockHint())
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Center)
        .margin({ bottom: Space.xl })

        Column({ space: Space.md }) {
          if (AppLock.mode() === 'pin' || AppLock.mode() === 'password') {
            Column() {
              TextInput({ text: this.current, placeholder: S.currentLockCredential() })
                .height(52)
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.surface_secondary'))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .type(AppLock.mode() === 'pin' ? InputType.NUMBER_PASSWORD : InputType.Password)
                .enabled(!this.busy)
                .onChange((v: string) => { this.current = v; })
                .onSubmit(() => { this.submit(); })
            }
            .width('100%')
            .padding(Space.md)
            .borderRadius(Radius.group)
            .backgroundColor($r('app.color.surface'))
          }

          BusyButton({
            label: S.unlockApp(),
            busy: this.busy,
            onAction: () => { this.submit(); },
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: 380 })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding({
        left: Space.xl,
        right: Space.xl,
        top: this.getUIContext().px2vp(this.statusTopPx),
        bottom: this.getUIContext().px2vp(this.bottomPx),
      })
      .backgroundColor($r('app.color.page'))
    } else {
      // App Lock settings screen
      Column() {
        PageHeader({
          title: S.appLock(),
          backEnabled: !this.busy,
          onBack: () => { Router.back(); },
        })

        Scroll() {
          Column() {
            if (AppLock.mode() === 'pin' || AppLock.mode() === 'password') {
              Column() {
                FormFieldLabel({ label: S.currentLockCredential(), topMargin: 0 })
                TextInput({ text: this.current, placeholder: S.currentLockCredential() })
                  .height(LayoutMetrics.inputHeight)
                  .borderRadius(Radius.control)
                  .backgroundColor($r('app.color.surface_secondary'))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .type(AppLock.mode() === 'pin' ? InputType.NUMBER_PASSWORD : InputType.Password)
                  .enabled(!this.busy)
                  .onChange((v: string) => { this.current = v; })
              }
              .width('100%')
              .padding(Space.md)
              .margin({ bottom: Space.md })
              .borderRadius(Radius.group)
              .backgroundColor($r('app.color.surface'))
            }

            Column() {
              ForEach(LOCK_MODES, (mode: LockMode, idx: number) => {
                Column() {
                  Button({ type: ButtonType.Normal }) {
                    Row({ space: 12 }) {
                      Text(this.label(mode))
                        .fontSize(TypeScale.body)
                        .fontWeight(mode === this.mode ? FontWeight.Medium : FontWeight.Regular)
                        .fontColor(mode === this.mode ? $r('app.color.accent') : $r('app.color.text_primary'))
                        .layoutWeight(1)
                      if (mode === this.mode) {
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
                  .onClick(() => { this.mode = mode; })

                  if (idx < LOCK_MODES.length - 1) {
                    InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
                  }
                }
              }, (mode: LockMode) => mode)
            }
            .width('100%')
            .borderRadius(Radius.group)
            .backgroundColor($r('app.color.surface'))
            .clip(true)

            if (this.mode === 'pin' || this.mode === 'password') {
              Column() {
                FormFieldLabel({ label: this.mode === 'pin' ? S.pinHint() : S.newPassword(), topMargin: 0 })
                TextInput({ text: this.secret, placeholder: this.mode === 'pin' ? S.pinHint() : S.newPassword() })
                  .height(LayoutMetrics.inputHeight)
                  .borderRadius(Radius.control)
                  .backgroundColor($r('app.color.surface_secondary'))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .type(this.mode === 'pin' ? InputType.NUMBER_PASSWORD : InputType.Password)
                  .enabled(!this.busy)
                  .onChange((v: string) => { this.secret = v; })

                FormFieldLabel({ label: S.confirmPassword(), topMargin: 14 })
                TextInput({ text: this.confirmation, placeholder: S.confirmPassword() })
                  .height(LayoutMetrics.inputHeight)
                  .borderRadius(Radius.control)
                  .backgroundColor($r('app.color.surface_secondary'))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .type(this.mode === 'pin' ? InputType.NUMBER_PASSWORD : InputType.Password)
                  .enabled(!this.busy)
                  .onChange((v: string) => { this.confirmation = v; })
              }
              .width('100%')
              .padding(Space.md)
              .margin({ top: Space.md })
              .borderRadius(Radius.group)
              .backgroundColor($r('app.color.surface'))
            }

            if (this.mode !== 'off') {
              SectionHeader({ title: S.lockAfter() })
              Column() {
                Row({ space: 12 }) {
                  Text(S.lockAfter())
                    .fontSize(TypeScale.body)
                    .fontColor($r('app.color.text_primary'))
                    .layoutWeight(1)
                  Select([
                    { value: S.lockImmediately() },
                    { value: S.lockSeconds(30) },
                    { value: S.lockSeconds(60) },
                    { value: S.lockSeconds(300) },
                  ])
                    .selected(Math.max(0, LOCK_TIMEOUTS.indexOf(this.timeout)))
                    .value(this.timeoutLabel(this.timeout))
                    .fontColor($r('app.color.text_secondary'))
                    .backgroundColor($r('app.color.surface_secondary'))
                    .borderRadius(Radius.sm)
                    .onSelect((index: number) => { this.timeout = LOCK_TIMEOUTS[index]; })
                }
                .width('100%')
                .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })
              }
              .width('100%')
              .borderRadius(Radius.group)
              .backgroundColor($r('app.color.surface'))
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
          .padding({ left: LayoutMetrics.pageGutter, right: LayoutMetrics.pageGutter, top: Space.xs, bottom: Space.xl })
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)

        Column() {
          BusyButton({
            label: S.save(),
            busy: this.busy,
            onAction: () => { this.submit(); },
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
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
}
