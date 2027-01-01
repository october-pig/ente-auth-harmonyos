import { common } from '@kit.AbilityKit';
import { Configuration } from '../account/Configuration';
import { AccountSettingsService, ActiveSession, EmailMfa } from '../account/AccountSettingsService';
import { isValidEmail } from '../utils/Clipboard';
import { ConfirmDialog } from './HomePage';
import { estimatePasswordStrength, MILD_STRENGTH_THRESHOLD } from './OnboardingFlow';
import { PageHeader, BusyButton } from '../components/NativeControls';
import { UserService } from '../account/UserService';
import { S } from '../app/AppStrings';
import { Router } from './Router';
import { Toast } from '../utils/Toast';
import { EventBus, Events } from '../events/EventBus';
import { AuthenticatorService } from '../services/AuthenticatorService';

@Component
export struct AccountPasswordPage {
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
      if (!this.isReset) {
        PageHeader({ title: S.changePassword(), backEnabled: !this.busy, onBack: () => { Router.back(); } })
      }
      Scroll() {
        Column({ space: 16 }) {
          if (this.isReset) {
            Text(S.recoveredResetPassword()).fontSize(22).fontWeight(FontWeight.Bold)
          } else {
            TextInput({ text: this.current, placeholder: S.currentPassword() })
              .type(InputType.Password).enabled(!this.busy)
              .onChange((text: string) => { this.current = text; })
          }
          TextInput({ text: this.replacement, placeholder: S.newPassword() })
            .type(InputType.Password).enabled(!this.busy)
            .onChange((text: string) => { this.replacement = text; })
          TextInput({ text: this.confirmation, placeholder: S.confirmPassword() })
            .type(InputType.Password).enabled(!this.busy)
            .onChange((text: string) => { this.confirmation = text; })
          Row({ space: 8 }) {
            Text(S.signOutOtherDevices()).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.otherDevices }).enabled(!this.busy)
              .onChange((selected: boolean) => { this.otherDevices = selected; })
          }.width('100%')
          BusyButton({ label: S.save(), busy: this.busy, onAction: () => { this.submit(); } })
        }.width('100%').constraintSize({ maxWidth: 520 }).padding(24)
      }.layoutWeight(1).width('100%').align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor($r('app.color.page'))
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
      PageHeader({ title: this.title(), onBack: () => { Router.back(); } })
      Scroll() {
        Column({ space: 16 }) {
          if (!this.verified) {
            TextInput({ text: this.password, placeholder: S.currentPassword() }).type(InputType.Password)
              .onChange((value: string) => { this.password = value; })
            Button(S.verify()).enabled(!this.busy && !!this.password)
              .onClick(() => { this.run(() => this.verify()); })
          } else if (this.mode === 'account-recovery') {
            Text(S.recoveryKeyDescription())
            Text(this.phrase).fontSize(20)
          } else if (this.mode === 'account-passkeys') {
            Button(S.openPasskey()).enabled(!this.busy).onClick(() => { this.run(async () => {
              const link = await this.service.passkeyManagementLink();
              if (this.visible && !this.inBackground) { await (getContext(this) as common.UIAbilityContext).openLink(link); }
            }); })
          } else if (this.mode === 'account-delete') {
            Text(S.deleteWarning())
            if (this.counts.length === 3) {
              Text(S.deletePhotos(this.counts[0]))
              Text(S.deleteCodes(this.counts[1]))
              Text(S.deleteLocker(this.counts[2]))
            }
            Select([{ value: S.deleteMissing() }, { value: S.deleteBehaviour() }, { value: S.deleteAnother() },
              { value: S.deleteOther() }]).value(S.deleteReason()).onSelect((index: number) => { this.reason = index; })
            TextInput({ text: this.feedback, placeholder: S.deleteFeedback() }).onChange((v: string) => { this.feedback = v; })
            TextInput({ text: this.acknowledged, placeholder: S.confirmAccountEmail() })
              .onChange((v: string) => { this.acknowledged = v.trim(); })
            Button(S.deleteAccount()).enabled(!this.busy && this.reason >= 0 &&
              this.acknowledged === Configuration.instance.getEmail()).backgroundColor($r('app.color.danger'))
              .onClick(() => { this.run(async () => {
                if (await ConfirmDialog.show(S.deleteAccount(), S.deleteWarning(), S.delete())) {
                  await this.service.deleteAccount(this.reasons[this.reason], this.feedback);
                }
              }); })
          } else if (this.mode === 'account-email') {
            TextInput({ text: this.email, placeholder: S.newEmail() }).enabled(!this.codeSent && !this.busy)
              .onChange((value: string) => { this.email = value.trim(); })
            if (this.codeSent) {
              TextInput({ text: this.ott, placeholder: S.verificationCode() }).type(InputType.Number)
                .onChange((value: string) => { this.ott = value.trim(); })
            }
            Button(this.codeSent ? S.verify() : S.continuePage()).enabled(!this.busy && isValidEmail(this.email))
              .onClick(() => { this.run(async () => {
                if (!this.codeSent) { await this.service.requestEmailCode(this.email); this.codeSent = true; }
                else { await this.service.changeEmail(this.email, this.ott); if (this.visible) { Router.back(); } }
              }); })
          } else if (this.mode === 'account-sessions') {
            ForEach(this.sessions, (item: ActiveSession) => {
              Column({ space: 6 }) {
                Text(item.prettyUA).fontWeight(FontWeight.Medium)
                Text(item.ip)
                if (this.service.isCurrent(item)) { Text(S.currentDevice()) }
                else {
                  Button(S.endSession()).enabled(!this.busy).onClick(() => { this.run(async () => {
                    if (await ConfirmDialog.show(S.endSession(), S.endSessionConfirm(), S.endSession())) {
                      await this.service.revoke(item);
                      this.sessions = await this.service.sessions();
                    }
                  }); })
                }
              }.width('100%').padding(12)
            }, (item: ActiveSession, index: number) => index.toString() + item.prettyUA + item.ip)
          } else if (this.mfa !== undefined) {
            Text(this.mfa.isEmailMFAEnabled ? S.emailMfaOn() : S.emailMfaOff())
            if (this.mfa.isEmailMFAEnabled && !this.mfa.canDisableEmailMFA) { Text(S.emailMfaLegacy()) }
            Button(S.emailVerification()).enabled(!this.busy && (!this.mfa.isEmailMFAEnabled || this.mfa.canDisableEmailMFA))
              .onClick(() => { this.run(async () => {
                if (this.mfa !== undefined && await ConfirmDialog.show(S.emailVerification(), S.emailMfaConfirm(), S.save())) {
                  await this.service.changeEmailMfa(!this.mfa.isEmailMFAEnabled);
                  this.mfa = await this.service.emailMfa();
                }
              }); })
          }
        }.width('100%').constraintSize({ maxWidth: 540 }).padding(20)
      }.layoutWeight(1).width('100%').align(Alignment.Top)
    }.width('100%').height('100%')
  }
}
