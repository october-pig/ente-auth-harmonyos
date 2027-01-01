import { bundleManager } from '@kit.AbilityKit';
import { DrawableDescriptor } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';

export function supportsLauncherIcons(): boolean {
  return deviceInfo.sdkApiVersion >= 26 && typeof bundleManager.getAlternateIcons === 'function' &&
    typeof bundleManager.setAlternateIcon === 'function';
}

class LauncherChoice {
  name: string;
  icon: DrawableDescriptor;
  label: string;

  constructor(name: string, icon: DrawableDescriptor, label: string) {
    this.name = name;
    this.icon = icon;
    this.label = label;
  }
}

@Component
export struct LauncherSettings {
  @State selected: string = '';
  @State available: LauncherChoice[] = [];
  @State busy: boolean = true;
  @State failed: boolean = false;

  aboutToAppear(): void { this.refresh(); }

  private async refresh(): Promise<void> {
    try {
      const icons = await bundleManager.getAlternateIcons();
      if (!this.available.length) {
        const resources = getContext(this).resourceManager;
        const choices: LauncherChoice[] = [
          new LauncherChoice('', resources.getDrawableDescriptorByName('ente_auth'), S.launcherBase())
        ];
        const labels = new Map<string, string>([
          ['modern', S.launcherModern()], ['light', S.lightMode()], ['dark', S.darkMode()], ['shield', S.launcherShield()]
        ]);
        for (const item of icons) {
          choices.push(new LauncherChoice(item.iconName, resources.getDrawableDescriptor(item.iconId),
            labels.get(item.iconName) ?? item.iconName));
        }
        this.available = choices;
      }
      this.selected = icons.find((item: bundleManager.AlternateIconInfo) => item.enabled)?.iconName ?? '';
      this.failed = !icons.length;
    } catch (_error) { this.failed = true; }
    finally { this.busy = false; }
  }

  private async select(name: string): Promise<void> {
    if (this.busy || this.selected === name) { return; }
    this.busy = true;
    try {
      await bundleManager.setAlternateIcon(name);
      await this.refresh();
      Toast.show(!this.failed && this.selected === name ? S.launcherSuccess() : S.launcherFailure());
    } catch (_error) { Toast.show(S.launcherFailure()); }
    finally { this.busy = false; }
  }

  build() {
    Column() {
      if (this.failed) {
        Text(S.launcherFailure()).padding(16)
      } else if (!this.available.length) {
        LoadingProgress().width(40).height(40)
      } else {
        ForEach(this.available, (item: LauncherChoice) => {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 16 }) {
              Image(item.icon).width(52).height(52).borderRadius(13)
              Text(item.label).fontSize(16).layoutWeight(1).fontColor($r('sys.color.ohos_id_color_primary'))
              if (this.selected === item.name) {
                SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(24).fontColor([$r('app.color.accent')])
              }
            }.width('100%').padding(14)
          }.width('100%').backgroundColor(Color.Transparent).enabled(!this.busy)
            .onClick(() => { this.select(item.name); })
        }, (item: LauncherChoice) => item.name || 'base')
      }
    }.width('100%').backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
  }
}
