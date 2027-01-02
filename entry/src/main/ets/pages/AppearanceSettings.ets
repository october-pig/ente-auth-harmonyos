import { ConfigurationConstant, common } from '@kit.AbilityKit';
import { i18n } from '@kit.LocalizationKit';
import { Preferences } from '../storage/Preferences';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import { InsetDivider } from '../components/NativeControls';
import { LayoutMetrics, Radius, Space, TypeScale } from '../theme/DesignTokens';

export async function applyTheme(context: common.Context): Promise<void> {
  const mode = await Preferences.getIntOr('appearanceTheme', 0);
  context.getApplicationContext().setColorMode(mode === 1 ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT :
    (mode === 2 ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET));
}

@Component
export struct AppearanceSettings {
  @State themeIndex: number = 0;
  @State languageIndex: number = 0;
  @StorageProp('compactMode') compact: boolean = false;
  @State busy: boolean = true;
  private languages: string[] = ['default', 'zh-Hans', 'en-US'];

  aboutToAppear(): void { this.load(); }

  private async load(): Promise<void> {
    try {
      this.themeIndex = await Preferences.getIntOr('appearanceTheme', 0);
      this.languageIndex = Math.max(0, this.languages.indexOf(await Preferences.getStringOr('appearanceLanguage', 'default')));
    } finally { this.busy = false; }
  }

  private async choose(type: string, index: number): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try {
      if (type === 'theme') {
        await Preferences.setInt('appearanceTheme', index);
        await applyTheme(getContext(this));
        this.themeIndex = index;
      } else if (type === 'language') {
        i18n.System.setAppPreferredLanguage(this.languages[index]);
        await Preferences.setString('appearanceLanguage', this.languages[index]);
        this.languageIndex = index;
        Toast.show(S.languageRestart());
      } else {
        await Preferences.setBool('vi.compactMode', index === 1);
        AppStorage.setOrCreate<boolean>('compactMode', index === 1);
      }
    } catch (_error) { Toast.show(S.settingsSaveFailed()); }
    finally { this.busy = false; }
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        Text(S.theme())
          .fontSize(TypeScale.body)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
        Select([{ value: S.systemTheme() }, { value: S.lightMode() }, { value: S.darkMode() }])
          .selected(this.themeIndex)
          .value([S.systemTheme(), S.lightMode(), S.darkMode()][this.themeIndex])
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.surface_secondary'))
          .borderRadius(Radius.sm)
          .onSelect((index: number) => { this.choose('theme', index); })
      }
      .width('100%')
      .constraintSize({ minHeight: LayoutMetrics.rowMinHeight })
      .padding({ left: Space.md, right: Space.md, top: 10, bottom: 10 })

      InsetDivider({ insetStart: Space.md, insetEnd: Space.md })

      Row({ space: 12 }) {
        Text(S.language())
          .fontSize(TypeScale.body)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
        Select([{ value: S.systemTheme() }, { value: S.chineseName() }, { value: S.englishName() }])
          .selected(this.languageIndex)
          .value([S.systemTheme(), S.chineseName(), S.englishName()][this.languageIndex])
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.surface_secondary'))
          .borderRadius(Radius.sm)
          .onSelect((index: number) => { this.choose('language', index); })
      }
      .width('100%')
      .constraintSize({ minHeight: LayoutMetrics.rowMinHeight })
      .padding({ left: Space.md, right: Space.md, top: 10, bottom: 10 })

      InsetDivider({ insetStart: Space.md, insetEnd: Space.md })

      Row({ space: 12 }) {
        Text(S.compactLayout())
          .fontSize(TypeScale.body)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.compact })
          .selectedColor($r('app.color.accent_fill'))
          .accessibilityText(S.compactLayout())
          .onChange((v: boolean) => { if (v !== this.compact) { this.choose('compact', v ? 1 : 0); } })
      }
      .width('100%')
      .constraintSize({ minHeight: LayoutMetrics.rowMinHeight })
      .padding({ left: Space.md, right: Space.md, top: 10, bottom: 10 })
    }
    .enabled(!this.busy)
    .width('100%')
    .borderRadius(Radius.group)
    .backgroundColor($r('app.color.surface'))
    .clip(true)
  }
}
