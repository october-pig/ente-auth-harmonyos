import { common } from '@kit.AbilityKit';
import { Configuration } from '../account/Configuration';
import { AccountSettingsService, ActiveSession, EmailMfa } from '../account/AccountSettingsService';
import { isValidEmail } from '../utils/Clipboard';
import { ConfirmDialog } from './HomePage';
import { estimatePasswordStrength, MILD_STRENGTH_THRESHOLD } from './OnboardingFlow';
import {
  BusyButton,
  CalloutBanner,
  EmptyStateView,
  FormFieldLabel,
  InsetDivider,
  MnemonicGrid,
  PageHeader,
  PasswordStrengthBar,
  SectionHeader,
} from '../components/NativeControls';
import { UserService } from '../account/UserService';
import { S } from '../app/AppStrings';
import { Router } from './Router';
import { Toast } from '../utils/Toast';
import { EventBus, Events } from '../events/EventBus';
import { AuthenticatorService } from '../services/AuthenticatorService';
import { LayoutMetrics, Radius, Space, TypeScale } from '../theme/DesignTokens';

@Component
export struct AccountPasswordPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @Prop isReset: boolean = false;
  @State current: string = '';
  @State replacement: string = '';
  @State confirmation: string = '';
  @State otherDevices: boolean = false;
  @State busy: boolean = false;
  private visible: boolean = false;

  aboutToAppear(): void { this.visible = true; }
  aboutToDisappear(): void { this.visible = false; }

  build() {
    Column() {
      PageHeader({
        title: this.isReset ? S.recoveredResetPassword() : S.changePassword(),
        showBack: !this.isReset,
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column({ space: Space.md }) {
          Column() {
            if (!this.isReset) {
              FormFieldLabel({ label: S.currentPassword(), topMargin: 0 })
              TextInput({ text: this.current, placeholder: S.currentPassword() })
                .height(LayoutMetrics.inputHeight)
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.surface_secondary'))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .type(InputType.Password)
                .enabled(!this.busy)
                .onChange((text: string) => { this.current = text; })
            }

            FormFieldLabel({ label: S.newPassword(), topMargin: this.isReset ? 0 : 14 })
            TextInput({ text: this.replacement, placeholder: S.newPassword() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Password)
              .enabled(!this.busy)
              .onChange((text: string) => { this.replacement = text; })

            PasswordStrengthBar({
              strength: estimatePasswordStrength(this.replacement),
              visible: this.replacement.length > 0,
            })

            FormFieldLabel({ label: S.confirmPassword(), topMargin: 14 })
            TextInput({ text: this.confirmation, placeholder: S.confirmPassword() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Password)
              .enabled(!this.busy)
              .onChange((text: string) => { this.confirmation = text; })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          Row({ space: 12 }) {
            Text(S.signOutOtherDevices())
              .fontSize(TypeScale.body)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.otherDevices })
              .selectedColor($r('app.color.accent_fill'))
              .enabled(!this.busy)
              .onChange((selected: boolean) => { this.otherDevices = selected; })
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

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

  private async submit(): Promise<void> {
    if (this.busy) { return; }
    if (this.replacement !== this.confirmation) {
      Toast.show(S.passwordsDoNotMatch());
      return;
    }
    if (estimatePasswordStrength(this.replacement) <= MILD_STRENGTH_THRESHOLD || (!this.isReset && this.current.length === 0)) {
      Toast.show(S.passwordStrengthError());
      return;
    }
    this.busy = true;
    const current = this.isReset ? undefined : this.current;
    const replacement = this.replacement;
    this.current = '';
    this.replacement = '';
    this.confirmation = '';
    try {
      await UserService.changePassword(replacement, this.otherDevices, current);
      if (this.isReset) {
        EventBus.fire(Events.SIGNED_IN, null);
        AuthenticatorService.instance.init();
        Router.goToAuthenticatedRoot();
      } else if (this.visible) {
        Router.back();
      }
      if (this.visible) { Toast.show(S.passwordUpdated()); }
    } catch (_error) {
      if (this.visible) { Toast.show(S.passwordUpdateFailed()); }
    } finally {
      if (this.visible) { this.busy = false; }
    }
  }
}

@Component
export struct AccountSettingsPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @StorageProp('appInBackground') @Watch('conceal') inBackground: boolean = false;
  private verificationEpoch: number = 0;

  private conceal(): void {
    if (this.inBackground) {
      this.verificationEpoch++;
      this.phrase = '';
      this.password = '';
      this.ott = '';
      this.verified = false;
    }
  }
  @Prop mode: string = '';
  @State verified: boolean = false;
  @State password: string = '';
  @State email: string = '';
  @State codeSent: boolean = false;
  @State ott: string = '';
  @State counts: number[] = [];
  @State reason: number = -1;
  @State feedback: string = '';
  @State acknowledged: string = '';
  private reasons: string[] = ['missing_feature', 'unexpected_behaviour', 'found_another_service', 'not_listed'];
  @State phrase: string = '';
  @State busy: boolean = false;
  @State sessions: ActiveSession[] = [];
  @State mfa: EmailMfa | undefined = undefined;
  private service: AccountSettingsService = new AccountSettingsService();
  private visible: boolean = false;

  aboutToAppear(): void { this.visible = true; }
  aboutToDisappear(): void {
    this.visible = false;
    this.verificationEpoch++;
    this.password = '';
    this.phrase = '';
    this.ott = '';
  }

  private title(): string {
    if (this.mode === 'account-passkeys') { return S.passkeys(); }
    if (this.mode === 'account-delete') { return S.deleteAccount(); }
    if (this.mode === 'account-email') { return S.changeEmail(); }
    if (this.mode === 'account-recovery') { return S.recoveryKeyTitle(); }
    return this.mode === 'account-sessions' ? S.activeSessions() : S.emailVerification();
  }

  private selectedReasonLabel(): string {
    const labels: string[] = [S.deleteMissing(), S.deleteBehaviour(), S.deleteAnother(), S.deleteOther()];
    return this.reason >= 0 && this.reason < labels.length ? labels[this.reason] : S.deleteReason();
  }

  private async run(operation: () => Promise<void>): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try { this.service.assertCurrent(); await operation(); }
    catch (_error) { if (this.visible) { Toast.show(S.somethingWentWrong()); } }
    finally { if (this.visible) { this.busy = false; } }
  }

  private async verify(): Promise<void> {
    const epoch = this.verificationEpoch;
    const password = this.password;
    this.password = '';
    await Configuration.instance.verifyCurrentPassword(password);
    if (!this.visible || epoch !== this.verificationEpoch || this.inBackground) { return; }
    this.service.assertCurrent();
    if (this.mode === 'account-recovery') {
      const phrase = await Configuration.instance.getRecoveryMnemonic();
      if (this.visible && epoch === this.verificationEpoch && !this.inBackground) { this.phrase = phrase; }
    }
    if (this.mode === 'account-sessions') { this.sessions = await this.service.sessions(); }
    if (this.mode === 'account-delete') { this.counts = await this.service.deletionSummary() ?? []; }
    if (this.mode === 'account-mfa') { this.mfa = await this.service.emailMfa(); }
    if (this.visible && epoch === this.verificationEpoch && !this.inBackground) { this.verified = true; }
    else { this.phrase = ''; this.sessions = []; }
  }

  build() {
    Column() {
      PageHeader({
        title: this.title(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column({ space: Space.md }) {
          if (!this.verified) {
            CalloutBanner({
              message: S.verifyIdentityHint(),
              tone: this.mode === 'account-delete' ? 'danger' : 'info',
              symbol: $r('sys.symbol.lock_shield'),
            })

            Column() {
              FormFieldLabel({ label: S.currentPassword(), topMargin: 0 })
              TextInput({ text: this.password, placeholder: S.currentPassword() })
                .height(LayoutMetrics.inputHeight)
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.surface_secondary'))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .type(InputType.Password)
                .enabled(!this.busy)
                .onChange((value: string) => { this.password = value; })
                .onSubmit(() => {
                  if (this.password.length > 0) { this.run(() => this.verify()); }
                })
            }
            .width('100%')
            .padding(Space.md)
            .borderRadius(Radius.group)
            .backgroundColor($r('app.color.surface'))

            BusyButton({
              label: S.verify(),
              busy: this.busy,
              buttonEnabled: !!this.password,
              onAction: () => { this.run(() => this.verify()); },
            })
          } else if (this.mode === 'account-recovery') {
            CalloutBanner({
              message: S.recoveryKeyDescription(),
              tone: 'warning',
              symbol: $r('sys.symbol.key_shield'),
            })
            MnemonicGrid({ phrase: this.phrase })
          } else if (this.mode === 'account-passkeys') {
            CalloutBanner({
              message: S.passkeyInstructions(),
              tone: 'info',
              symbol: $r('sys.symbol.key_shield'),
            })
            BusyButton({
              label: S.openPasskey(),
              busy: this.busy,
              onAction: () => {
                this.run(async () => {
                  const link = await this.service.passkeyManagementLink();
                  if (this.visible && !this.inBackground) {
                    await (getContext(this) as common.UIAbilityContext).openLink(link);
                  }
                });
              },
            })
          } else if (this.mode === 'account-delete') {
            CalloutBanner({
              message: S.deleteWarning(),
              tone: 'danger',
              symbol: $r('sys.symbol.exclamationmark_triangle'),
            })

            if (this.counts.length === 3) {
              Column() {
                Row() {
                  Text(S.deletePhotos(this.counts[0]))
                    .fontSize(15)
                    .fontColor($r('app.color.text_primary'))
                    .fontFeature('"tnum" 1')
                }
                .width('100%')
                .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })
                InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
                Row() {
                  Text(S.deleteCodes(this.counts[1]))
                    .fontSize(15)
                    .fontColor($r('app.color.text_primary'))
                    .fontFeature('"tnum" 1')
                }
                .width('100%')
                .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })
                InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
                Row() {
                  Text(S.deleteLocker(this.counts[2]))
                    .fontSize(15)
                    .fontColor($r('app.color.text_primary'))
                    .fontFeature('"tnum" 1')
                }
                .width('100%')
                .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })
              }
              .width('100%')
              .borderRadius(Radius.group)
              .backgroundColor($r('app.color.surface'))
            }

            Column() {
              FormFieldLabel({ label: S.deleteReason(), topMargin: 0 })
              Select([
                { value: S.deleteMissing() },
                { value: S.deleteBehaviour() },
                { value: S.deleteAnother() },
                { value: S.deleteOther() },
              ])
                .width('100%')
                .height(LayoutMetrics.inputHeight)
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.surface_secondary'))
                .fontColor($r('app.color.text_primary'))
                .value(this.selectedReasonLabel())
                .onSelect((index: number) => { this.reason = index; })

              FormFieldLabel({ label: S.deleteFeedback(), topMargin: 14 })
              TextInput({ text: this.feedback, placeholder: S.deleteFeedback() })
                .height(LayoutMetrics.inputHeight)
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.surface_secondary'))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .onChange((v: string) => { this.feedback = v; })

              FormFieldLabel({ label: S.confirmAccountEmail(), topMargin: 14 })
              TextInput({ text: this.acknowledged, placeholder: Configuration.instance.getEmail() ?? S.email() })
                .height(LayoutMetrics.inputHeight)
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.surface_secondary'))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .type(InputType.Email)
                .onChange((v: string) => { this.acknowledged = v.trim(); })
            }
            .width('100%')
            .padding(Space.md)
            .borderRadius(Radius.group)
            .backgroundColor($r('app.color.surface'))

            BusyButton({
              label: S.deleteAccount(),
              busy: this.busy,
              destructive: true,
              buttonEnabled: this.reason >= 0 && this.acknowledged === Configuration.instance.getEmail(),
              onAction: () => {
                this.run(async () => {
                  if (await ConfirmDialog.show(S.deleteAccount(), S.deleteWarning(), S.delete())) {
                    await this.service.deleteAccount(this.reasons[this.reason], this.feedback);
                  }
                });
              },
            })
          } else if (this.mode === 'account-email') {
            Column() {
              FormFieldLabel({ label: S.newEmail(), topMargin: 0 })
              TextInput({ text: this.email, placeholder: S.newEmail() })
                .height(LayoutMetrics.inputHeight)
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.surface_secondary'))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .type(InputType.Email)
                .enabled(!this.codeSent && !this.busy)
                .onChange((value: string) => { this.email = value.trim(); })

              if (this.codeSent) {
                FormFieldLabel({ label: S.verificationCode(), topMargin: 14 })
                TextInput({ text: this.ott, placeholder: '000000' })
                  .height(52)
                  .borderRadius(Radius.control)
                  .backgroundColor($r('app.color.surface_secondary'))
                  .fontColor($r('app.color.text_primary'))
                  .placeholderColor($r('app.color.text_tertiary'))
                  .type(InputType.Number)
                  .fontSize(22)
                  .fontWeight(FontWeight.Bold)
                  .fontFeature('"tnum" 1')
                  .letterSpacing(6)
                  .textAlign(TextAlign.Center)
                  .onChange((value: string) => { this.ott = value.trim(); })
              }
            }
            .width('100%')
            .padding(Space.md)
            .borderRadius(Radius.group)
            .backgroundColor($r('app.color.surface'))

            BusyButton({
              label: this.codeSent ? S.verify() : S.continuePage(),
              busy: this.busy,
              buttonEnabled: isValidEmail(this.email),
              onAction: () => {
                this.run(async () => {
                  if (!this.codeSent) { await this.service.requestEmailCode(this.email); this.codeSent = true; }
                  else { await this.service.changeEmail(this.email, this.ott); if (this.visible) { Router.back(); } }
                });
              },
            })
          } else if (this.mode === 'account-sessions') {
            if (this.sessions.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.phone'),
                title: S.noResult(),
              })
            } else {
              Column() {
                ForEach(this.sessions, (item: ActiveSession, idx: number) => {
                  Column() {
                    Row({ space: 12 }) {
                      Stack() {
                        SymbolGlyph($r('sys.symbol.phone'))
                          .fontSize(18)
                          .fontColor([this.service.isCurrent(item) ? $r('app.color.accent') : $r('app.color.text_secondary')])
                      }
                      .width(38)
                      .height(38)
                      .borderRadius(11)
                      .backgroundColor(this.service.isCurrent(item)
                        ? $r('app.color.accent_surface') : $r('app.color.surface_secondary'))

                      Column({ space: 3 }) {
                        Text(item.prettyUA)
                          .fontSize(15)
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.text_primary'))
                          .width('100%')
                        Text(item.ip)
                          .fontSize(13)
                          .fontColor($r('app.color.text_secondary'))
                          .fontFeature('"tnum" 1')
                          .width('100%')
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      if (this.service.isCurrent(item)) {
                        Text(S.currentDevice())
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.accent'))
                          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                          .borderRadius(Radius.pill)
                          .backgroundColor($r('app.color.accent_surface'))
                      } else {
                        Button(S.endSession(), { type: ButtonType.Normal })
                          .height(34)
                          .padding({ left: 12, right: 12 })
                          .borderRadius(Radius.sm)
                          .fontSize(13)
                          .fontWeight(FontWeight.Medium)
                          .backgroundColor($r('app.color.danger_surface'))
                          .fontColor($r('app.color.danger'))
                          .enabled(!this.busy)
                          .onClick(() => {
                            this.run(async () => {
                              if (await ConfirmDialog.show(S.endSession(), S.endSessionConfirm(), S.endSession())) {
                                await this.service.revoke(item);
                                this.sessions = await this.service.sessions();
                              }
                            });
                          })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                    .padding({ left: Space.md, right: Space.md, top: 14, bottom: 14 })

                    if (idx < this.sessions.length - 1) {
                      InsetDivider({ insetStart: 66, insetEnd: Space.md })
                    }
                  }
                }, (item: ActiveSession, index: number) => index.toString() + item.prettyUA + item.ip)
              }
              .width('100%')
              .borderRadius(Radius.group)
              .backgroundColor($r('app.color.surface'))
              .clip(true)
            }
          } else if (this.mfa !== undefined) {
            Column({ space: 10 }) {
              Row({ space: 10 }) {
                Stack() {
                  SymbolGlyph($r('sys.symbol.envelope'))
                    .fontSize(18)
                    .fontColor([this.mfa.isEmailMFAEnabled ? $r('app.color.success') : $r('app.color.text_secondary')])
                }
                .width(38)
                .height(38)
                .borderRadius(11)
                .backgroundColor(this.mfa.isEmailMFAEnabled
                  ? $r('app.color.success_surface') : $r('app.color.surface_secondary'))

                Text(this.mfa.isEmailMFAEnabled ? S.emailMfaOn() : S.emailMfaOff())
                  .fontSize(16)
                  .fontWeight(600)
                  .fontColor($r('app.color.text_primary'))
                  .layoutWeight(1)
              }
              .width('100%')

              if (this.mfa.isEmailMFAEnabled && !this.mfa.canDisableEmailMFA) {
                Text(S.emailMfaLegacy())
                  .fontSize(13)
                  .lineHeight(19)
                  .fontColor($r('app.color.text_secondary'))
                  .width('100%')
              }
            }
            .width('100%')
            .padding(Space.md)
            .borderRadius(Radius.group)
            .backgroundColor($r('app.color.surface'))

            BusyButton({
              label: S.emailVerification(),
              busy: this.busy,
              buttonEnabled: !this.mfa.isEmailMFAEnabled || this.mfa.canDisableEmailMFA,
              onAction: () => {
                this.run(async () => {
                  if (this.mfa !== undefined && await ConfirmDialog.show(S.emailVerification(), S.emailMfaConfirm(), S.save())) {
                    await this.service.changeEmailMfa(!this.mfa.isEmailMFAEnabled);
                    this.mfa = await this.service.emailMfa();
                  }
                });
              },
            })
          }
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
