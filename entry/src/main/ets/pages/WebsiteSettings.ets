import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { S } from '../app/AppStrings';
import { Configuration } from '../account/Configuration';
import { Code } from '../models/Code';
import { websiteHost } from '../models/Websites';
import { OtpType } from '../otp/OtpTypes';
import { getOTP } from '../otp/TotpUtil';
import { WebsiteIcons } from '../services/WebsiteIcons';
import { CodeStore } from '../store/CodeStore';
import { Clipboard } from '../utils/Clipboard';
import { Toast } from '../utils/Toast';
import { Router } from './Router';

@Component
export struct WebsiteSettings {
  @State iconsAllowed: boolean = WebsiteIcons.enabled();
  @State busy: boolean = false;
  @State loading: boolean = true;
  @State failed: boolean = false;
  @State query: string = '';
  @State linked: Code[] = [];
  @StorageProp('appInBackground') @Watch('visibilityChanged') inBackground: boolean = false;
  private epoch: number = 0;
  private revision: number = Configuration.instance.getAccountRevision();

  aboutToAppear(): void { this.loadSites(); }
  aboutToDisappear(): void { this.conceal(); }

  private visibilityChanged(): void {
    if (this.inBackground) { this.conceal(); }
    else { this.loadSites(); }
  }

  private conceal(): void {
    this.epoch++;
    this.linked = [];
    this.query = '';
    this.loading = true;
  }

  private async loadSites(): Promise<void> {
    const epoch = this.epoch;
    try {
      const codes = await CodeStore.instance.getAllCodes();
      if (this.inBackground || epoch !== this.epoch) { return; }
      Configuration.instance.assertAccountWork(this.revision);
      this.failed = false;
      this.linked = codes.filter((c: Code) => !c.hasError && !c.isTrashed &&
        c.type !== OtpType.hotp && c.display.websites.length > 0);
    } catch (_error) { if (epoch === this.epoch) { this.failed = true; } }
    finally { if (epoch === this.epoch) { this.loading = false; } }
  }

  private matches(): Code[] {
    const host = websiteHost(this.query);
    return this.query.trim() ? this.linked.filter((c: Code) => c.display.websites.includes(host)) : this.linked;
  }

  private async change(value: boolean): Promise<void> {
    if (this.busy || this.iconsAllowed === value) { return; }
    this.iconsAllowed = value;
    this.busy = true;
    try {
      if (value) {
        const result = await promptAction.showDialog({ title: S.websiteIcons(), message: S.websiteConsent(),
          buttons: [{ text: S.cancel(), color: $r('app.color.accent') },
            { text: S.websiteEnable(), color: $r('app.color.accent') }] });
        if (result.index !== 1 || this.inBackground || Router.currentName() !== 'settings-websites') { return; }
      }
      const cfg = Configuration.instance;
      await cfg.withAccountStorage(this.revision, async () => {
        cfg.assertAccountWork(this.revision);
        await WebsiteIcons.setEnabled(value);
      });
    } catch (_error) { Toast.show(S.settingsSaveFailed()); }
    finally {
      this.iconsAllowed = WebsiteIcons.enabled();
      AppStorage.setOrCreate<boolean>('websiteIcons', this.iconsAllowed);
      this.busy = false;
    }
  }

  private async copy(entry: Code): Promise<void> {
    if (this.busy || this.inBackground) { return; }
    const epoch = this.epoch;
    this.busy = true;
    try {
      const otp = await getOTP(entry);
      Configuration.instance.assertAccountWork(this.revision);
      if (epoch !== this.epoch || this.inBackground ||
        Router.currentName() !== 'settings-websites' || AppStorage.get<boolean>('appLocked')) {
        return;
      }
      await Clipboard.copyCode(otp, getContext(this) as common.UIAbilityContext);
      Toast.show(S.copiedToClipboard());
    } catch (_error) { Toast.show(S.somethingWentWrong()); }
    finally { this.busy = false; }
  }

  build() {
    Column({ space: 14 }) {
      Column({ space: 10 }) {
        Row() {
          Text(S.websiteIcons()).layoutWeight(1).fontSize(16)
          Toggle({ type: ToggleType.Switch, isOn: this.iconsAllowed }).enabled(!this.busy)
            .accessibilityText(S.websiteIcons()).onChange((v: boolean) => { this.change(v); })
        }.width('100%')
        Text(S.websiteConsent()).fontSize(13).fontColor($r('sys.color.ohos_id_color_secondary')).width('100%')
      }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.surface'))
      Text(S.websiteHelp()).fontSize(14).width('100%')
      Search({ value: this.query, placeholder: S.websiteHint() }).onChange((v: string) => { this.query = v; })
      if (this.loading) { LoadingProgress().width(36).height(36) }
      else if (this.failed) { Text(S.somethingWentWrong()) }
      else if (this.matches().length === 0) {
        Text(this.linked.length ? S.noResult() : S.websiteNoEntries()).fontColor($r('sys.color.ohos_id_color_secondary'))
      } else {
        Column() {
          ForEach(this.matches(), (code: Code) => {
            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text(code.issuerAccount).fontSize(16).width('100%')
                Text(code.display.websites.join(', ')).fontSize(13).width('100%')
                  .fontColor($r('sys.color.ohos_id_color_secondary'))
              }.layoutWeight(1)
              Button(S.copyCodes()).enabled(!this.busy).onClick(() => { this.copy(code); })
            }.width('100%').padding(14)
          }, (code: Code) => code.selectionKey)
        }.width('100%').borderRadius(20).backgroundColor($r('app.color.surface'))
      }
    }.width('100%')
  }
}
