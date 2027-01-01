import { wearEngine } from '@kit.WearEngine';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { S } from '../app/AppStrings';
import { Configuration } from '../account/Configuration';
import { CodeStore } from '../store/CodeStore';
import { inspectWatchCodes, WatchOmission, WatchSummary } from '../services/WatchCompatibility';

class WatchInfo {
  label: string;
  capable: boolean;
  constructor(label: string, capable: boolean) {
    this.label = label;
    this.capable = capable;
  }
}

@Component
export struct WatchSettings {
  @State watches: WatchInfo[] = [];
  @State message: string = '';
  @State summary: WatchSummary | undefined = undefined;
  @State busy: boolean = false;
  @State loadFailed: boolean = false;
  @StorageProp('appInBackground') @Watch('visibilityChanged') inBackground: boolean = false;
  private epoch: number = 0;
  private revision: number = Configuration.instance.getAccountRevision();

  aboutToAppear(): void { this.inspect(); }
  aboutToDisappear(): void { this.conceal(); }

  private visibilityChanged(): void {
    if (this.inBackground) { this.conceal(); }
    else { this.inspect(); }
  }

  private conceal(): void {
    this.epoch++;
    this.summary = undefined;
    this.watches = [];
    this.message = '';
    this.busy = false;
  }

  private async inspect(): Promise<void> {
    const epoch = this.epoch;
    try {
      const codes = await CodeStore.instance.getAllCodes(undefined, false);
      if (epoch !== this.epoch || this.inBackground) { return; }
      Configuration.instance.assertAccountWork(this.revision);
      this.summary = inspectWatchCodes(codes);
      this.loadFailed = false;
    } catch (_error) { if (epoch === this.epoch) { this.loadFailed = true; } }
  }

  private reason(code: number): string {
    if (code === 1008500004) { return S.watchUnauthorized(); }
    if (code === 1008500006 || code === 1008500008 || code === 1008500009) { return S.watchConsent(); }
    if (code === 1008509999) { return S.watchServiceError(); }
    return S.watchCheckFailed();
  }

  private async check(): Promise<void> {
    if (this.busy || this.inBackground) { return; }
    if (!canIUse('SystemCapability.Health.WearEngine')) { this.message = S.watchUnsupported(); return; }
    const epoch = this.epoch;
    this.busy = true;
    this.watches = [];
    this.message = '';
    try {
      const client = wearEngine.getDeviceClient(getContext(this) as common.UIAbilityContext);
      const devices = await client.getConnectedDevices();
      const watches: WatchInfo[] = [];
      for (const device of devices) {
        if (epoch !== this.epoch) { return; }
        if (device.category !== wearEngine.DeviceCategory.WATCH && !device.isSmartWatch) { continue; }
        const capable = await device.isWearEngineCapabilitySupported(wearEngine.WearEngineCapability.P2P_COMMUNICATION);
        watches.push(new WatchInfo(device.name || device.model || S.watchCheck(), capable));
      }
      if (epoch !== this.epoch) { return; }
      this.watches = watches;
      if (!watches.length) { this.message = S.watchOffline(); }
    } catch (error) {
      if (epoch === this.epoch) { this.message = this.reason((error as BusinessError).code); }
    } finally { if (epoch === this.epoch) { this.busy = false; } }
  }

  build() {
    Column({ space: 16 }) {
      Column({ space: 14 }) {
        Text(S.watchInfo()).width('100%').fontSize(15)
        Button(S.watchCheckNow()).enabled(!this.busy).width('100%').onClick(() => { this.check(); })
        if (this.busy) { LoadingProgress().height(32).width(32) }
        if (this.message) { Text(this.message).width('100%').fontSize(14) }
        ForEach(this.watches, (watch: WatchInfo) => {
          Text(watch.label).fontWeight(FontWeight.Medium).width('100%')
          Text(watch.capable ? S.watchReady() : S.watchNoP2p()).fontSize(14).width('100%')
        })
        Text(S.watchNoSync()).width('100%').fontSize(13).fontColor($r('sys.color.ohos_id_color_secondary'))
      }.width('100%').padding(16).backgroundColor($r('app.color.surface')).borderRadius(20)
      if (this.loadFailed) {
        Text(S.somethingWentWrong())
      } else if (this.summary !== undefined) {
        Column({ space: 12 }) {
          Row() {
            Text(S.watchCompatible()).layoutWeight(1)
            Text(this.summary.compatible.toString()).fontWeight(FontWeight.Medium)
          }.width('100%')
          Row() {
            Text(S.watchOmitted()).layoutWeight(1)
            Text(this.summary.omitted.length.toString()).fontWeight(FontWeight.Medium)
          }.width('100%')
          ForEach(this.summary.omitted, (item: WatchOmission) => {
            Divider()
            if (item.label) { Text(item.label).width('100%') }
            Text(item.counter ? S.watchCounter() : S.watchInvalid()).width('100%')
              .fontSize(13).fontColor($r('sys.color.ohos_id_color_secondary'))
          }, (item: WatchOmission, index: number) => index.toString())
        }.width('100%').padding(16).backgroundColor($r('app.color.surface')).borderRadius(20)
      }
    }.width('100%')
  }
}
