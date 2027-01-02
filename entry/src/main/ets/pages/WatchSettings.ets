import { wearEngine } from '@kit.WearEngine';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { S } from '../app/AppStrings';
import { Configuration } from '../account/Configuration';
import { CodeStore } from '../store/CodeStore';
import { inspectWatchCodes, WatchOmission, WatchSummary } from '../services/WatchCompatibility';
import { BusyButton, CalloutBanner, InsetDivider } from '../components/NativeControls';
import { Radius, Space, TypeScale } from '../theme/DesignTokens';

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
    Column({ space: Space.md }) {
      Column({ space: 14 }) {
        Row({ space: 12 }) {
          Stack() {
            SymbolGlyph($r('sys.symbol.watch'))
              .fontSize(20)
              .fontColor([$r('app.color.accent')])
          }
          .width(40)
          .height(40)
          .borderRadius(12)
          .backgroundColor($r('app.color.accent_surface'))

          Text(S.watchInfo())
            .fontSize(14)
            .lineHeight(20)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        BusyButton({
          label: S.watchCheckNow(),
          busy: this.busy,
          onAction: () => { this.check(); },
        })

        if (this.message) {
          CalloutBanner({
            message: this.message,
            tone: 'warning',
            symbol: $r('sys.symbol.info_circle'),
          })
        }

        if (this.watches.length > 0) {
          Column() {
            ForEach(this.watches, (watch: WatchInfo, idx: number) => {
              Column() {
                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text(watch.label)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text_primary'))
                    Text(watch.capable ? S.watchReady() : S.watchNoP2p())
                      .fontSize(13)
                      .fontColor(watch.capable ? $r('app.color.success') : $r('app.color.warning'))
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .padding({ top: 10, bottom: 10 })
                if (idx < this.watches.length - 1) {
                  InsetDivider({ insetStart: 0, insetEnd: 0 })
                }
              }
            }, (watch: WatchInfo, idx: number) => `${idx}_${watch.label}`)
          }
          .width('100%')
        }

        Text(S.watchNoSync())
          .width('100%')
          .fontSize(12)
          .lineHeight(18)
          .fontColor($r('app.color.text_tertiary'))
      }
      .width('100%')
      .padding(Space.md)
      .backgroundColor($r('app.color.surface'))
      .borderRadius(Radius.group)

      if (this.loadFailed) {
        CalloutBanner({
          message: S.somethingWentWrong(),
          tone: 'danger',
          symbol: $r('sys.symbol.exclamationmark_triangle'),
        })
      } else if (this.summary !== undefined) {
        Column() {
          Row() {
            Text(S.watchCompatible())
              .fontSize(TypeScale.body)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
            Text(this.summary.compatible.toString())
              .fontSize(16)
              .fontWeight(600)
              .fontFeature('"tnum" 1')
              .fontColor($r('app.color.success'))
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: 14, bottom: 14 })

          InsetDivider({ insetStart: Space.md, insetEnd: Space.md })

          Row() {
            Text(S.watchOmitted())
              .fontSize(TypeScale.body)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)
            Text(this.summary.omitted.length.toString())
              .fontSize(16)
              .fontWeight(600)
              .fontFeature('"tnum" 1')
              .fontColor(this.summary.omitted.length > 0 ? $r('app.color.warning') : $r('app.color.text_secondary'))
          }
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: 14, bottom: 14 })

          ForEach(this.summary.omitted, (item: WatchOmission) => {
            Column() {
              InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
              Column({ space: 2 }) {
                if (item.label) {
                  Text(item.label)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                    .width('100%')
                }
                Text(item.counter ? S.watchCounter() : S.watchInvalid())
                  .width('100%')
                  .fontSize(13)
                  .fontColor($r('app.color.text_secondary'))
              }
              .width('100%')
              .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })
            }
          }, (item: WatchOmission, index: number) => index.toString())
        }
        .width('100%')
        .backgroundColor($r('app.color.surface'))
        .borderRadius(Radius.group)
        .clip(true)
      }
    }
    .width('100%')
  }
}
