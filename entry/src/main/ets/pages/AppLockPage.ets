import { AppLock, LockMode } from '../services/AppLock';
import { PageHeader } from '../components/NativeControls';
import { Router } from './Router';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';

@Component
export struct AppLockPage {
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
    Column() {
      if (this.settings) { PageHeader({ title: S.appLock(), onBack: () => { Router.back(); } }) }
      Scroll() {
        Column({ space: 14 }) {
          if (!this.settings) { Text(S.appLock()).fontSize(24).fontWeight(FontWeight.Bold) }
          if (AppLock.mode() === 'pin' || AppLock.mode() === 'password') {
            TextInput({ text: this.current, placeholder: S.currentLockCredential() }).type(InputType.Password)
              .onChange((v: string) => { this.current = v; })
          }
          if (this.settings) {
            ForEach(['off', 'device', 'pin', 'password'], (mode: LockMode) => {
              Button(this.label(mode)).backgroundColor(mode === this.mode ? $r('app.color.accent') : $r('app.color.surface'))
                .fontColor(mode === this.mode ? Color.White : $r('sys.color.ohos_id_color_primary'))
                .enabled(!this.busy).onClick(() => { this.mode = mode; })
            }, (mode: LockMode) => mode)
            if (this.mode === 'pin' || this.mode === 'password') {
              TextInput({ text: this.secret, placeholder: this.mode === 'pin' ? S.pinHint() : S.newPassword() })
                .type(InputType.Password).onChange((v: string) => { this.secret = v; })
              TextInput({ text: this.confirmation, placeholder: S.confirmPassword() }).type(InputType.Password)
                .onChange((v: string) => { this.confirmation = v; })
            }
            if (this.mode !== 'off') {
              Text(S.lockAfter())
              Select([{ value: S.lockImmediately() }, { value: S.lockSeconds(30) },
                { value: S.lockSeconds(60) }, { value: S.lockSeconds(300) }])
                .selected([0, 30, 60, 300].indexOf(this.timeout))
                .onSelect((index: number) => { this.timeout = [0, 30, 60, 300][index]; })
            }
          }
          Button(this.settings ? S.save() : S.unlockApp()).enabled(!this.busy).onClick(() => { this.submit(); })
        }.padding(24).width('100%').constraintSize({ maxWidth: 520 })
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor($r('app.color.page'))
  }
}
