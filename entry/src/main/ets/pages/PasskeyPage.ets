import { common } from '@kit.AbilityKit';
import { S } from '../app/AppStrings';
import { PageHeader } from '../components/NativeControls';
import { LoginResponse, PostLoginStep, UserService } from '../account/UserService';
import { Configuration } from '../account/Configuration';
import { Router } from './Router';
import { SessionIDParam } from './PageParams';
import { Toast } from '../utils/Toast';
import { EventBus, Events } from '../events/EventBus';
import { accountsPage } from '../account/AccountSettingsService';

@Component
export struct PasskeyPage {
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
    Column({ space: 14 }) {
      PageHeader({ title: S.passkeys(), onBack: () => { Router.back(); } })
      Text(S.passkeyInstructions())
      Button(S.openPasskey()).enabled(!this.busy).onClick(() => { this.proceed(true); })
      Button(S.verify()).enabled(!this.busy).onClick(() => { this.proceed(false); })
      if (this.hasTotp) {
        Button(S.useTotp()).enabled(!this.busy).onClick(() => {
          if (this.login) { Router.push('two-factor', new SessionIDParam(this.login.twoFactorSessionID)); }
        })
      }
    }.width('100%').height('100%').padding(16)
  }
}
