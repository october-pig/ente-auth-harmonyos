import { bundleManager } from '@kit.AbilityKit';
import { DrawableDescriptor } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import { EmptyStateView, InsetDivider } from '../components/NativeControls';
import { LayoutMetrics, Radius, Space, TypeScale } from '../theme/DesignTokens';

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
        EmptyStateView({
          symbol: $r('sys.symbol.exclamationmark_triangle'),
          title: S.launcherFailure(),
        })
      } else if (!this.available.length) {
        Row() {
          LoadingProgress().width(36).height(36).color($r('app.color.accent'))
        }.width('100%').height(160).justifyContent(FlexAlign.Center)
      } else {
        ForEach(this.available, (item: LauncherChoice, idx: number) => {
          Column() {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 14 }) {
                Image(item.icon)
                  .width(48)
                  .height(48)
                  .borderRadius(12)
                  .border({
                    width: this.selected === item.name ? 2 : 0.5,
                    color: this.selected === item.name ? $r('app.color.accent') : $r('app.color.divider'),
                  })
                Text(item.label)
                  .fontSize(TypeScale.body)
                  .fontWeight(this.selected === item.name ? 600 : FontWeight.Regular)
                  .fontColor(this.selected === item.name ? $r('app.color.accent') : $r('app.color.text_primary'))
                  .layoutWeight(1)
                if (this.selected === item.name) {
                  SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                    .fontSize(22)
                    .fontColor([$r('app.color.accent')])
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })
            }
            .width('100%')
            .constraintSize({ minHeight: LayoutMetrics.rowMinHeight })
            .backgroundColor(Color.Transparent)
            .enabled(!this.busy)
            .onClick(() => { this.select(item.name); })

            if (idx < this.available.length - 1) {
              InsetDivider({ insetStart: 78, insetEnd: Space.md })
            }
          }
        }, (item: LauncherChoice) => item.name || 'base')
      }
    }
    .width('100%')
    .backgroundColor($r('app.color.surface'))
    .borderRadius(Radius.group)
    .clip(true)
  }
}
