/**
 * Onboarding + login flow pages — mirror of upstream onboarding_page.dart and
 * the accounts package pages: create account / log in / offline mode,
 * email step → OTT step → password step (set or reentry) → recovery key
 * (signup) / SRP login / 2FA / recovery-by-key branches.
 */
import {
  BusyButton,
  CalloutBanner,
  FormFieldLabel,
  GhostActionButton,
  MnemonicGrid,
  PageHeader,
  PasswordStrengthBar,
  SecondaryButton,
} from '../components/NativeControls';
import { promptAction } from '@kit.ArkUI';
import { Configuration } from '../account/Configuration';
import { UserService, SrpAttributes, PostLoginStep } from '../account/UserService';
import { Router } from './Router.ets';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import { Bip39 } from '../account/Bip39';
import { KeyGenResult, KeyAttributes } from '../models/KeyAttributes';
import { LoginResponse } from '../account/UserService';
import { LoginModeParam, EmailFlowParam, SrpLoginParam, KeyGenResultParam, SessionIDParam } from './PageParams.ets';
import { AuthenticatorService } from '../services/AuthenticatorService';
import { isValidEmail } from '../utils/Clipboard';
import { Events, EventBus } from '../events/EventBus';
import { LayoutMetrics, Radius, Space, TypeScale } from '../theme/DesignTokens';

export const MILD_STRENGTH_THRESHOLD: number = 0.4;

/** Simple password strength estimator (0..1) mirroring the upstream library's spirit. */
export function estimatePasswordStrength(password: string): number {
  if (password.length === 0) {
    return 0;
  }
  let variety = 0;
  if (/[a-z]/.test(password)) {
    variety++;
  }
  if (/[A-Z]/.test(password)) {
    variety++;
  }
  if (/[0-9]/.test(password)) {
    variety++;
  }
  if (/[^a-zA-Z0-9]/.test(password)) {
    variety++;
  }
  const lengthScore: number = Math.min(1, password.length / 12);
  return lengthScore * (0.4 + 0.2 * variety);
}

@Component
export struct OnboardingPage {
  @StorageProp('uiStatusTopPx') statusTopPx: number = 0;
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State busy: boolean = false;

  private topInset(): number {
    return this.getUIContext().px2vp(this.statusTopPx);
  }

  private bottomInset(): number {
    return this.getUIContext().px2vp(this.bottomPx);
  }

  build() {
    Column() {
      // Quiet top-right self-hosted server trigger
      Row() {
        Blank()
        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.cloud'))
              .fontSize(15)
              .fontColor([$r('app.color.text_secondary')])
            Text(S.serverEndpoint())
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_secondary'))
          }
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        }
        .height(36)
        .borderRadius(18)
        .backgroundColor($r('app.color.surface'))
        .enabled(!this.busy)
        .onClick(() => { Router.push('endpoint', undefined); })
      }
      .width('100%')
      .padding({ left: Space.lg, right: Space.lg, top: this.topInset() + 12 })

      // Calm, confident brand focal block
      Column({ space: 10 }) {
        Image($r('app.media.ente_auth'))
          .width(80)
          .height(80)
          .borderRadius(22)
          .shadow({ radius: 20, color: '#1F000000', offsetY: 6 })
          .accessibilityText(S.appName())
          .margin({ bottom: 8 })

        Row({ space: 6 }) {
          Text('ente')
            .fontSize(32)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('Auth')
            .fontSize(32)
            .fontWeight(FontWeight.Regular)
            .fontColor($r('app.color.accent'))
        }

        Text(S.loginIntro())
          .fontSize(15)
          .lineHeight(22)
          .fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)
          .constraintSize({ maxWidth: 300 })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding({ left: Space.xl, right: Space.xl })

      // Grounded bottom action dock
      Column({ space: 10 }) {
        BusyButton({
          label: S.login(),
          busy: false,
          buttonEnabled: !this.busy,
          onAction: () => {
            Router.push('login-email', new LoginModeParam(false));
          },
        })
        SecondaryButton({
          label: S.createAccount(),
          elevated: true,
          buttonEnabled: !this.busy,
          onAction: () => {
            Router.push('login-email', new LoginModeParam(true));
          },
        })
        GhostActionButton({
          label: S.useOffline(),
          buttonEnabled: !this.busy,
          onAction: () => {
            this.optOffline();
          },
        })
        Text(S.unofficialPort())
          .fontSize(11)
          .lineHeight(16)
          .fontColor($r('app.color.text_tertiary'))
          .textAlign(TextAlign.Center)
          .width('100%')
          .margin({ top: 4 })
      }
      .width('100%')
      .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
      .padding({
        left: Space.xl,
        right: Space.xl,
        bottom: Space.lg + this.bottomInset(),
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.page'))
  }

  private async optOffline(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      await Configuration.instance.optForOfflineMode();
      await AuthenticatorService.instance.init();
      Router.goToAuthenticatedRoot();
    } catch (e) {
      Toast.show(S.unableToReadCodes());
    } finally {
      this.busy = false;
    }
  }
}

/** Combined login surface; signup and email verification retain their staged flows. */
@Component
export struct EmailEntryPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State email: string = '';
  @State password: string = '';
  @State isSignup: boolean = false;
  @State busy: boolean = false;

  aboutToAppear(): void {
    const param = Router.currentParam() as LoginModeParam | undefined;
    if (param !== undefined) { this.isSignup = param.isSignup; }
    const saved = Configuration.instance.getEmail();
    if (saved !== undefined) { this.email = saved; }
  }

  aboutToDisappear(): void { this.password = ''; }

  build() {
    Column() {
      PageHeader({
        title: this.isSignup ? S.createAccount() : S.login(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column() {
          Row({ space: 12 }) {
            Image($r('app.media.ente_auth'))
              .width(44)
              .height(44)
              .borderRadius(12)
              .accessibilityText(S.appName())
            Column({ space: 2 }) {
              Text(this.isSignup ? S.createAccount() : S.loginIntro())
                .fontSize(20)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
                .width('100%')
              Text(this.isSignup ? S.signupHelp() : S.loginHelp())
                .fontSize(13)
                .lineHeight(18)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .margin({ bottom: Space.lg })

          // Grouped credential surface
          Column() {
            FormFieldLabel({ label: S.email(), topMargin: 0 })
            TextInput({ text: this.email, placeholder: S.email() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Email)
              .enterKeyType(this.isSignup ? EnterKeyType.Done : EnterKeyType.Next)
              .enabled(!this.busy)
              .onChange((v: string) => { this.email = v; })
              .onSubmit(() => {
                if (this.isSignup) { this.submit(); }
              })

            if (!this.isSignup) {
              FormFieldLabel({ label: S.password(), topMargin: 16 })
              TextInput({ text: this.password, placeholder: S.password() })
                .height(LayoutMetrics.inputHeight)
                .borderRadius(Radius.control)
                .backgroundColor($r('app.color.surface_secondary'))
                .fontColor($r('app.color.text_primary'))
                .placeholderColor($r('app.color.text_tertiary'))
                .type(InputType.Password)
                .enterKeyType(EnterKeyType.Done)
                .enabled(!this.busy)
                .onChange((v: string) => { this.password = v; })
                .onSubmit(() => { this.submit(); })
            }
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          BusyButton({
            label: this.isSignup ? S.continuePage() : S.login(),
            busy: this.busy,
            onAction: () => { this.submit(); },
          })
            .margin({ top: Space.lg })

          if (!this.isSignup) {
            GhostActionButton({
              label: S.forgotPassword(),
              buttonEnabled: !this.busy,
              onAction: () => { this.requestEmailLogin(); },
            })
              .margin({ top: Space.xs })
          }

          Text(S.unofficialPort())
            .fontSize(12)
            .lineHeight(18)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .margin({ top: Space.lg })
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

  private async requestEmailLogin(): Promise<void> {
    if (this.busy) { return; }
    const email = this.email.trim();
    if (!isValidEmail(email)) { Toast.show(S.enterValidEmail()); return; }
    this.busy = true;
    this.password = '';
    try {
      await Configuration.instance.setEmail(email);
      await UserService.sendOtt(email, '', true);
      Router.push('login-ott', new EmailFlowParam(false, email));
    } catch (e) { Toast.show((e as Error).message); }
    finally { this.busy = false; }
  }

  private async submit(): Promise<void> {
    if (this.busy) {
      return;
    }
    const email: string = this.email.trim();
    if (!isValidEmail(email)) {
      Toast.show(S.enterValidEmail());
      return;
    }
    const password = this.password;
    this.busy = true;
    try {
      await Configuration.instance.setEmail(email);
      if (!this.isSignup) {
        const attrs: SrpAttributes | undefined =
          await UserService.resolveSrpAttributesForLogin(email);
        if (attrs !== undefined) {
          if (password.length === 0) { Toast.show(S.password()); return; }
          await completePasswordLogin(email, password, attrs);
          this.password = '';
          return;
        }
      }
      this.password = '';
      await UserService.sendOtt(email, this.isSignup ? 'signup' : 'login', true);
      Router.push('login-ott', new EmailFlowParam(this.isSignup, email));
    } catch (e) {
      Toast.show((e as Error).message);
    } finally {
      this.busy = false;
    }
  }
}

@Component
export struct OtpEntryPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State code: string = '';
  @State busy: boolean = false;
  @State isSignup: boolean = false;
  @State email: string = '';

  aboutToAppear(): void {
    const param = Router.currentParam() as EmailFlowParam | undefined;
    if (param !== undefined) {
      this.isSignup = param.isSignup;
      this.email = param.email;
    }
  }

  build() {
    Column() {
      PageHeader({
        title: S.enterCode(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column({ space: Space.md }) {
          if (this.email.length > 0) {
            Text(S.verifyEmailBody(this.email))
              .fontSize(15)
              .lineHeight(22)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
          }

          Column() {
            FormFieldLabel({ label: S.verificationCode(), topMargin: 0 })
            TextInput({ text: this.code, placeholder: '000000' })
              .height(56)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Number)
              .maxLength(6)
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontFeature('"tnum" 1')
              .letterSpacing(8)
              .textAlign(TextAlign.Center)
              .enabled(!this.busy)
              .onChange((v: string) => { this.code = v; })
              .onSubmit(() => { this.verify(); })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          BusyButton({
            label: S.verify(),
            busy: this.busy,
            buttonEnabled: this.code.trim().length > 0,
            onAction: () => { this.verify(); },
          })

          GhostActionButton({
            label: S.resendCode(),
            buttonEnabled: !this.busy,
            onAction: () => {
              UserService.sendOtt(this.email, this.isSignup ? 'signup' : 'login', true)
                .then(() => Toast.show(S.resendCode()));
            },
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

  private async verify(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const response = await UserService.verifyEmail(this.email, this.code.trim(),
        Configuration.instance.isLoggedIn() ? undefined : 'auth:');
      if (response.passkeySessionID.length > 0) {
        Router.push('passkey-login', response);
        return;
      }
      if (response.twoFactorSessionID.length > 0) {
        Router.push('two-factor', new SessionIDParam(response.twoFactorSessionID));
        return;
      }
      await UserService.saveLoginResponse(response, Configuration.instance);
      if (response.encryptedToken !== undefined) {
        Router.push('password-reenter', undefined);
      } else {
        Router.push('password-set', undefined);
      }
    } catch (e) {
      Toast.show((e as Error).message);
    } finally {
      this.busy = false;
    }
  }
}

@Component
export struct PasswordSetPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State password: string = '';
  @State confirmPassword: string = '';
  @State busy: boolean = false;

  build() {
    Column() {
      PageHeader({
        title: S.createAccount(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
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
              .enabled(!this.busy)
              .onChange((v: string) => { this.password = v; })

            PasswordStrengthBar({
              strength: estimatePasswordStrength(this.password),
              visible: this.password.length > 0,
            })

            FormFieldLabel({ label: S.confirmPassword(), topMargin: 16 })
            TextInput({ text: this.confirmPassword, placeholder: S.confirmPassword() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Password)
              .enabled(!this.busy)
              .onChange((v: string) => { this.confirmPassword = v; })
              .onSubmit(() => { this.completeSignup(); })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          BusyButton({
            label: S.continuePage(),
            busy: this.busy,
            onAction: () => { this.completeSignup(); },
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

  private async completeSignup(): Promise<void> {
    if (this.password !== this.confirmPassword) {
      Toast.show(S.passwordsDoNotMatch());
      return;
    }
    if (estimatePasswordStrength(this.password) <= MILD_STRENGTH_THRESHOLD) {
      Toast.show(S.passwordStrengthError());
      return;
    }
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const config = Configuration.instance;
      const revision = config.getAccountRevision();
      const result: KeyGenResult = await config.generateKey(this.password);
      config.assertRevision(revision);
      Router.push('recovery-key', new KeyGenResultParam(result, revision));
    } catch (e) {
      Toast.show((e as Error).message);
    } finally {
      this.busy = false;
    }
  }
}

@Component
export struct RecoveryKeyPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State mnemonic: string = '';
  @State ready: boolean = false;
  @State busy: boolean = false;
  private result: KeyGenResult | undefined = undefined;
  private revision: number = -1;
  private appearance: number = 0;

  aboutToAppear(): void {
    const appearance: number = ++this.appearance;
    const param = Router.currentParam() as KeyGenResultParam | undefined;
    if (param !== undefined) {
      this.result = param.result;
      this.revision = param.revision;
      Bip39.entropyToMnemonic(this.result.recoveryKey).then((m) => {
        if (appearance !== this.appearance || this.revision !== Configuration.instance.getAccountRevision()) { return; }
        this.mnemonic = m;
        this.ready = true;
      }).catch(() => {
        if (appearance === this.appearance) { Toast.show(S.somethingWentWrong()); }
      });
    }
  }

  aboutToDisappear(): void {
    this.appearance++;
    this.result = undefined;
  }

  build() {
    Column() {
      PageHeader({
        title: S.recoveryKeyTitle(),
        showBack: false,
      })

      Scroll() {
        Column({ space: Space.md }) {
          CalloutBanner({
            message: S.recoveryKeyDescription(),
            tone: 'warning',
            symbol: $r('sys.symbol.key_shield'),
          })

          if (this.ready) {
            MnemonicGrid({ phrase: this.mnemonic })
          } else {
            Row() {
              LoadingProgress().width(36).height(36).color($r('app.color.accent'))
            }
            .width('100%')
            .height(220)
            .justifyContent(FlexAlign.Center)
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
        .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.lg })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)

      Column() {
        BusyButton({
          label: S.iHaveSavedMyRecoveryKey(),
          busy: this.busy,
          buttonEnabled: this.ready,
          onAction: () => { this.finishSignup(); },
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
      .padding({
        left: Space.md,
        right: Space.md,
        top: Space.sm,
        bottom: Space.md + this.getUIContext().px2vp(this.bottomPx),
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.page'))
  }

  private async finishSignup(): Promise<void> {
    if (this.busy || this.result === undefined) {
      return;
    }
    this.busy = true;
    const appearance: number = this.appearance;
    try {
      const config = Configuration.instance;
      await UserService.setAttributes(this.result, config, this.revision);
      if (appearance !== this.appearance) { return; }
      config.assertRevision(this.revision);
      this.mnemonic = '';
      this.result = undefined;
      EventBus.fire(Events.SIGNED_IN, null);
      AuthenticatorService.instance.onlineSync();
      Router.goToAuthenticatedRoot();
    } catch (e) {
      if (appearance !== this.appearance) { return; }
      Toast.show((e as Error).message);
    } finally {
      if (appearance === this.appearance) { this.busy = false; }
    }
  }
}

@Component
export struct PasswordReentryPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State password: string = '';
  @State busy: boolean = false;
  @State showRecovery: boolean = false;
  private attrs: object | undefined = undefined;
  private email: string = '';

  aboutToAppear(): void {
    this.email = Configuration.instance.getEmail() ?? '';
  }

  build() {
    Column() {
      PageHeader({
        title: S.login(),
        subtitle: this.email,
        showBack: false,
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
              .enabled(!this.busy)
              .onChange((v: string) => { this.password = v; })
              .onSubmit(() => { this.reenter(); })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          BusyButton({
            label: S.continuePage(),
            busy: this.busy,
            onAction: () => { this.reenter(); },
          })

          GhostActionButton({
            label: S.loginWithRecoveryKey(),
            buttonEnabled: !this.busy,
            onAction: () => { Router.push('recover', undefined); },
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

  private async reenter(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const config = Configuration.instance;
      const keyAttributes = config.getKeyAttributes();
      if (keyAttributes === undefined) {
        Toast.show(S.sessionExpired());
        Router.goToOnboardingRoot();
        return;
      }
      let kek: Uint8Array;
      try {
        kek = await config.decryptSecretsAndGetKeyEncKey(this.password, keyAttributes);
      } catch (e) {
        Toast.show(S.incorrectPassword());
        this.busy = false;
        return;
      }
      UserService.registerSrpForExistingUsers(this.email, kek)
        .catch(() => {
        });
      EventBus.fire(Events.SIGNED_IN, null);
      AuthenticatorService.instance.onlineSync();
      Router.goToAuthenticatedRoot();
    } catch (e) {
      Toast.show((e as Error).message);
    } finally {
      this.busy = false;
    }
  }
}

@Component
export struct RecoverAccountPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State recoveryKey: string = '';
  @State busy: boolean = false;
  private appearance: number = 0;

  aboutToAppear(): void { this.appearance++; }

  aboutToDisappear(): void {
    this.appearance++;
  }

  build() {
    Column() {
      PageHeader({
        title: S.recoverAccount(),
        backEnabled: !this.busy,
        onBack: () => {
          this.appearance++;
          this.recoveryKey = '';
          Router.back();
        },
      })

      Scroll() {
        Column({ space: Space.md }) {
          CalloutBanner({
            message: S.recoveryKeyDescription(),
            tone: 'info',
            symbol: $r('sys.symbol.key_shield'),
          })

          Column() {
            FormFieldLabel({ label: S.recoveryKeyTitle(), topMargin: 0 })
            TextArea({ text: this.recoveryKey, placeholder: S.recoveryKeyTitle() })
              .height(136)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .enabled(!this.busy)
              .onChange((v: string) => { this.recoveryKey = v; })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          BusyButton({
            label: S.continuePage(),
            busy: this.busy,
            buttonEnabled: this.recoveryKey.trim().length > 0,
            onAction: () => { this.recover(); },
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

  private async recover(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    const appearance: number = this.appearance;
    const revision: number = Configuration.instance.getAccountRevision();
    const input: string = this.recoveryKey;
    this.recoveryKey = '';
    try {
      await Configuration.instance.recover(input, () => this.appearance === appearance);
      if (appearance !== this.appearance) { return; }
      Configuration.instance.assertRevision(revision);
      Router.goToAuthenticatedRoot();
    } catch (e) {
      if (appearance !== this.appearance || revision !== Configuration.instance.getAccountRevision()) { return; }
      promptAction.showDialog({
        title: S.incorrectRecoveryKey(),
        message: S.incorrectRecoveryKeyMessage(),
        buttons: [{ text: S.ok(), color: $r('app.color.accent') }],
      });
    } finally {
      if (appearance === this.appearance) { this.busy = false; }
    }
  }
}

/** SRP password login page. */
@Component
export struct SrpLoginPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State password: string = '';
  @State busy: boolean = false;
  private email: string = '';
  private attrs: SrpAttributes | undefined = undefined;

  aboutToAppear(): void {
    const param = Router.currentParam() as SrpLoginParam | undefined;
    if (param !== undefined) {
      this.email = param.email;
      this.attrs = param.attrs;
    }
  }

  build() {
    Column() {
      PageHeader({
        title: S.login(),
        subtitle: this.email,
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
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
              .enabled(!this.busy)
              .onChange((v: string) => { this.password = v; })
              .onSubmit(() => { this.login(); })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          BusyButton({
            label: S.continuePage(),
            busy: this.busy,
            onAction: () => { this.login(); },
          })

          GhostActionButton({
            label: S.forgotPassword(),
            buttonEnabled: !this.busy,
            onAction: () => {
              UserService.sendOtt(this.email, '', true).then(() => {
                Router.push('login-ott', new EmailFlowParam(false, this.email));
              });
            },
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

  private async login(): Promise<void> {
    if (this.busy) {
      return;
    }
    const attrs = this.attrs;
    if (attrs === undefined) {
      Router.back();
      return;
    }
    this.busy = true;
    try {
      await completePasswordLogin(this.email, this.password, attrs);
    } catch (e) {
      Toast.show((e as Error).message);
    } finally {
      this.busy = false;
    }
  }
}

/** Two-factor TOTP verification page. */
@Component
export struct TwoFactorPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State code: string = '';
  @State busy: boolean = false;
  private sessionID: string = '';

  aboutToAppear(): void {
    const param = Router.currentParam() as SessionIDParam | undefined;
    if (param !== undefined) {
      this.sessionID = param.sessionID;
    }
  }

  build() {
    Column() {
      PageHeader({
        title: S.twoFactorAuthentication(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column({ space: Space.md }) {
          Text(S.enterSixDigitCode())
            .fontSize(15)
            .lineHeight(22)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')

          Column() {
            TextInput({ text: this.code, placeholder: '000000' })
              .height(56)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Number)
              .maxLength(6)
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontFeature('"tnum" 1')
              .letterSpacing(8)
              .textAlign(TextAlign.Center)
              .enabled(!this.busy)
              .onChange((v: string) => { this.code = v; })
              .onSubmit(() => { this.verify2fa(); })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          BusyButton({
            label: S.verify(),
            busy: this.busy,
            buttonEnabled: this.code.trim().length > 0,
            onAction: () => { this.verify2fa(); },
          })

          GhostActionButton({
            label: S.lostDevice(),
            buttonEnabled: !this.busy,
            onAction: () => { Toast.show(S.lostDevice()); },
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

  private async verify2fa(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const response: LoginResponse = await UserService.verifyTwoFactor(this.sessionID, this.code.trim());
      await UserService.saveLoginResponse(response, Configuration.instance);
      Router.resetTo('password-reenter', undefined);
    } catch (e) {
      const message: string = (e as Error).message;
      if (message.includes('Session expired')) {
        Toast.show(S.sessionExpired());
        Router.back();
      } else {
        Toast.show(message);
      }
    } finally {
      this.busy = false;
    }
  }
}

/** Presentation orchestration copied from the verified SRP page; service semantics unchanged. */
async function completePasswordLogin(email: string, password: string, attrs: SrpAttributes): Promise<void> {
  const response = await UserService.loginWithPassword(email, password, attrs);
  const step: PostLoginStep = UserService.postLoginStep(response);
  if (step === PostLoginStep.passkey) {
    Router.push('passkey-login', response);
    return;
  }
  if (step === PostLoginStep.twoFactor) {
    Router.push('two-factor', new SessionIDParam(response.twoFactorSessionID));
    return;
  }
  await UserService.saveLoginResponse(response, Configuration.instance);
  const keyAttributes: KeyAttributes = Configuration.instance.getKeyAttributes() as KeyAttributes;
  await Configuration.instance.decryptSecretsAndGetKeyEncKey(password, keyAttributes);
  EventBus.fire(Events.SIGNED_IN, null);
  AuthenticatorService.instance.onlineSync();
  Router.goToAuthenticatedRoot();
}
