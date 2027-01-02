import { common } from '@kit.AbilityKit';
import { S } from '../app/AppStrings';
import {
  BusyButton,
  CalloutBanner,
  GhostActionButton,
  PageHeader,
  SecondaryButton,
} from '../components/NativeControls';
import { LoginResponse, PostLoginStep, UserService } from '../account/UserService';
import { Configuration } from '../account/Configuration';
import { Router } from './Router';
import { SessionIDParam } from './PageParams';
import { Toast } from '../utils/Toast';
import { EventBus, Events } from '../events/EventBus';
import { accountsPage } from '../account/AccountSettingsService';
import { LayoutMetrics, Space } from '../theme/DesignTokens';

@Component
export struct PasskeyPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  private login?: LoginResponse;
  private visible: boolean = false;
  private returned: boolean = false;
  private onReturn: (session: string) => void = (session: string) => {
    if (!this.visible || Router.currentParam() !== this.login || session !== this.login?.passkeySessionID) { return; }
    if (this.busy) { this.returned = true; } else { this.proceed(false); }
  };
  @State busy: boolean = false;
  @State hasTotp: boolean = false;

  aboutToAppear(): void {
    this.login = Router.currentParam() as LoginResponse;
    this.hasTotp = !!this.login?.twoFactorSessionID;
    this.visible = true;
    EventBus.on<string>(Events.PASSKEY_RETURNED, this.onReturn);
  }

  aboutToDisappear(): void {
    this.visible = false;
    EventBus.off<string>(Events.PASSKEY_RETURNED, this.onReturn);
  }

  private async proceed(openBrowser: boolean): Promise<void> {
    const login = this.login;
    if (this.busy || !login || login.accountRevision === undefined) { return; }
    this.busy = true;
    try {
      const cfg = Configuration.instance;
      cfg.assertRevision(login.accountRevision);
      if (openBrowser) {
        const url = accountsPage(login.accountsUrl, '/passkeys/verify') + '?passkeySessionID=' +
          encodeURIComponent(login.passkeySessionID) + '&redirect=enteauth%3A%2F%2Fpasskey&clientPackage=io.ente.auth';
        await (getContext(this) as common.UIAbilityContext).openLink(url);
        return;
      }
      const result = await UserService.pollPasskey(login.passkeySessionID, login.accountRevision);
      if (!this.visible) { return; }
      if (result === undefined) { Toast.show(S.passkeyPending()); return; }
      if (UserService.postLoginStep(result) !== PostLoginStep.complete || !result.encryptedToken || !result.keyAttributes) {
        throw new Error('Incomplete passkey login');
      }
      await UserService.saveLoginResponse(result, cfg);
      if (this.visible) { Router.resetTo('password-reenter', undefined); }
    } catch (_error) { if (this.visible) { Toast.show(S.somethingWentWrong()); } }
    finally {
      if (this.visible) {
        this.busy = false;
        if (openBrowser && this.returned) { this.returned = false; this.proceed(false); }
      }
    }
  }

  build() {
    Column() {
      PageHeader({
        title: S.passkeys(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column({ space: Space.md }) {
          CalloutBanner({
            message: S.passkeyInstructions(),
            tone: 'info',
            symbol: $r('sys.symbol.key_shield'),
          })

          BusyButton({
            label: S.openPasskey(),
            busy: this.busy,
            onAction: () => { this.proceed(true); },
          })

          SecondaryButton({
            label: S.verify(),
            elevated: true,
            buttonEnabled: !this.busy,
            onAction: () => { this.proceed(false); },
          })

          if (this.hasTotp) {
            GhostActionButton({
              label: S.useTotp(),
              buttonEnabled: !this.busy,
              onAction: () => {
                if (this.login) { Router.push('two-factor', new SessionIDParam(this.login.twoFactorSessionID)); }
              },
            })
          }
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
