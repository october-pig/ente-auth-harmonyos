/** Search and native destinations for account and app settings. */
import { common, bundleManager } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { Configuration } from '../account/Configuration';
import { LocalBackup } from '../services/LocalBackup';
import { AppLock } from '../services/AppLock';
import { WatchSettings } from './WatchSettings';
import { WebsiteSettings } from './WebsiteSettings';
import { LauncherSettings, supportsLauncherIcons } from './LauncherSettings';
import { TagOrderSettings } from './TagOrderSettings';
import { promptAction } from '@kit.ArkUI';
import { PreferenceService } from '../services/PreferenceService';
import { AppearanceSettings } from './AppearanceSettings';
import { S } from '../app/AppStrings';
import { Router } from './Router';
import { UserService } from '../account/UserService';
import { Toast } from '../utils/Toast';

const PROJECT_URL: string = 'https://github.com/october-pig/ente-auth-harmonyos';
const SETTINGS_LINKS: Map<string, string> = new Map<string, string>([
  ['faq', 'https://ente.com/help/auth/faq/'],
  ['suggest', PROJECT_URL + '/issues/new?title=%5BFeature%5D%20'],
  ['report', PROJECT_URL + '/issues/new?title=%5BBug%5D%20'],
  ['releases', PROJECT_URL + '/releases'],
  ['project', PROJECT_URL],
  ['upstream', 'https://github.com/ente/ente/tree/main/mobile/apps/auth'],
  ['notices', PROJECT_URL + '/blob/main/THIRD_PARTY_NOTICES.md'],
  ['privacy', 'https://ente.com/privacy/'],
  ['terms', 'https://ente.com/terms/']
]);

async function openSettingsLink(context: common.UIAbilityContext, key: string): Promise<void> {
  const link = SETTINGS_LINKS.get(key);
  if (!link) { return; }
  try { await context.openLink(link); }
  catch (_error) { Toast.show(S.settingsCannotOpen()); }
}

function supportsMinimize(): boolean {
  return deviceInfo.deviceType === 'phone' || deviceInfo.deviceType === 'tablet';
}

@Component
export struct SettingsSection {
  @StorageProp('uiStatusTopPx') statusTopPx: number = 0;
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @Prop accountConfigured: boolean = false;
  onNavigate: (route: string) => void = (route: string) => { Router.push(route, undefined); };
  @State query: string = '';
  private results(): Array<string[]> {
    const items: string[][] = [[S.security(), 'settings-security'], [S.data(), 'settings-data'], [S.appearance(), 'settings-appearance'],
      [S.hideCodes(), 'hide-codes'], [S.appLock(), 'app-lock'], [S.language(), 'settings-appearance'], [S.theme(), 'settings-appearance'],
      [S.compactLayout(), 'settings-appearance'], [S.import(), 'import'], [S.export(), 'export'],
      [S.localBackups(), 'local-backups'], [S.duplicateCodes(), 'duplicates'], [S.about(), 'settings-about'],
      [S.showLargeIcons(), 'icons'], [S.autoFocusSearch(), 'focus'], [S.tagOrder(), 'settings-tags'],
      [S.watchCheck(), 'settings-watch'], [S.websiteIcons(), 'settings-websites'], [S.websiteTitle(), 'settings-websites'],
      [S.support(), 'settings-support'], [S.faq(), 'faq'], [S.settingsFeedback(), 'settings-support'],
      [S.settingsSuggest(), 'settings-support'], [S.settingsRelease(), 'releases'], [S.settingsNotices(), 'notices'],
      [S.github(), 'project'], [S.privacyPolicy(), 'privacy'], [S.terms(), 'terms'], [S.version(), 'settings-about']];
    if (supportsLauncherIcons()) { items.push([S.launcherChoice(), 'settings-launcher']); }
    if (supportsMinimize()) { items.push([S.minimizeOnCopy(), 'minimize']); }
    if (this.accountConfigured) {
      items.push([S.changeEmail(), 'account-email'], [S.changePassword(), 'account-password'],
        [S.recoveryKeyTitle(), 'account-recovery'], [S.emailVerification(), 'account-mfa'],
        [S.passkeys(), 'account-passkeys'], [S.deleteAccount(), 'account-delete'], [S.activeSessions(), 'account-sessions'], [S.accountSection(), 'settings-account'], [S.logout(), 'logout']);
    } else { items.push([S.serverEndpoint(), 'endpoint'], [S.login(), 'login']); }
    return items.filter((row: string[]) => row[0].toLowerCase().includes(this.query.trim().toLowerCase()));
  }
  @State logoutBusy: boolean = false;
  @State hideCodes: boolean = false;
  @State hideCodesDraft: boolean = false;
  @State hideCodesSaving: boolean = false;

  aboutToAppear(): void {
    PreferenceService.shouldHideCodes().then((v) => {
      this.hideCodes = v;
      if (!this.hideCodesSaving) { this.hideCodesDraft = v; }
    });
  }

  @Builder
  private HideCodesRow() {
    SettingToggle({
      label: S.hideCodes(), detail: S.settingsHideHint(),
      value: this.hideCodesDraft,
      toggleEnabled: !this.hideCodesSaving,
      onChange: async (v: boolean) => {
        if (this.hideCodesSaving || v === this.hideCodesDraft) {
          return;
        }
        // Set the UI draft before the busy flag can redraw this component.
        // Otherwise native isOn is reset to the old value and fires a
        // second, opposite onChange even while the switch is disabled.
        this.hideCodesDraft = v;
        this.hideCodesSaving = true;
        try {
          await PreferenceService.setShouldHideCodes(v);
          this.hideCodes = v;
        } catch (e) {
          this.hideCodesDraft = this.hideCodes;
          Toast.show(S.settingsSaveFailed());
        } finally {
          this.hideCodesSaving = false;
        }
      },
    })
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Search({ value: this.query, placeholder: S.search() }).onChange((v: string) => { this.query = v; })
        if (this.query.trim()) {
          Column() {
            ForEach(this.results(), (item: string[]) => {
              if (item[1] === 'hide-codes') {
                this.HideCodesRow()
              } else if (item[1] === 'icons' || item[1] === 'focus' || item[1] === 'minimize') {
                CodePreference({ kind: item[1], label: item[0] })
              } else {
                SettingRow({ label: item[0], onTap: () => {
                  if (item[1] === 'logout') { this.logout(); }
                  else if (item[1] === 'login') { Router.goToOnboardingRoot(); }
                  else if (SETTINGS_LINKS.has(item[1])) {
                    openSettingsLink(getContext(this) as common.UIAbilityContext, item[1]);
                  } else { this.onNavigate(item[1]); }
                } })
              }
            }, (item: string[]) => item[0])
          }.width('100%').backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          if (this.results().length === 0) { Text(S.noResult()) }
        } else {
          if (this.accountConfigured) {
            Column() {
              SettingRow({ label: S.accountSection(), detail: Configuration.instance.getEmail() ?? '',
                onTap: () => { this.onNavigate('settings-account'); } })
            }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          } else {
            Column() {
              SettingRow({ label: S.login(), detail: S.settingsLoginHint(), color: $r('app.color.accent'),
                onTap: () => { Router.goToOnboardingRoot(); } })
            }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          }
          SectionTitle({ title: S.settings() })
          Column() {
            SettingRow({ label: S.data(), detail: S.settingsDataHint(), onTap: () => { this.onNavigate('settings-data'); } })
            SettingRow({ label: S.security(), detail: this.accountConfigured ? S.settingsSecurityHint() : S.settingsLockHint(),
              onTap: () => { this.onNavigate('settings-security'); } })
            SettingRow({ label: S.appearance(), detail: S.settingsLayout(),
              onTap: () => { this.onNavigate('settings-appearance'); } })
          }.borderRadius(20).clip(true).backgroundColor($r('app.color.surface'))
          SectionTitle({ title: S.general() })
          Column() {
            this.HideCodesRow()
            CodePreference({ kind: 'icons', label: S.showLargeIcons(), detail: S.settingsLargeHint() })
            CodePreference({ kind: 'focus', label: S.autoFocusSearch(), detail: S.settingsFocusHint() })
            if (supportsMinimize()) {
              CodePreference({ kind: 'minimize', label: S.minimizeOnCopy(), detail: S.settingsCopyHint() })
            }
            SettingRow({ label: S.websiteTitle(), detail: S.websiteIcons(), onTap: () => { this.onNavigate('settings-websites'); } })
            SettingRow({ label: S.watchCheck(), onTap: () => { this.onNavigate('settings-watch'); } })
            SettingRow({ label: S.tagOrder(), onTap: () => { this.onNavigate('settings-tags'); } })
          }.borderRadius(20).clip(true).backgroundColor($r('app.color.surface'))
          Column() {
            if (!this.accountConfigured) {
              SettingRow({ label: S.serverEndpoint(), onTap: () => { this.onNavigate('endpoint'); } })
            }
            SettingRow({ label: S.support(), onTap: () => { this.onNavigate('settings-support'); } })
            SettingRow({ label: S.about(), onTap: () => { this.onNavigate('settings-about'); } })
          }.borderRadius(20).clip(true).backgroundColor($r('app.color.surface'))
          if (this.accountConfigured) {
            Column() {
              SettingRow({ label: S.logout(), color: $r('app.color.danger'), rowEnabled: !this.logoutBusy,
                onTap: () => { this.logout(); } })
            }.borderRadius(20).clip(true).backgroundColor($r('app.color.surface'))
          }
        }
        Text(S.unofficialPort()).fontSize(13).fontColor($r('sys.color.ohos_id_color_secondary'))
          .width('100%').padding({ top: 12, bottom: 16 })
      }.padding(16).width('100%').constraintSize({ maxWidth: 720 })
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
      .padding({ top: 56 + this.getUIContext().px2vp(this.statusTopPx), bottom: this.getUIContext().px2vp(this.bottomPx) })
  }

  private async logout(): Promise<void> {
    if (this.logoutBusy) { return; }
    this.logoutBusy = true;
    try {
      const cfg = Configuration.instance;
      const revision = cfg.getAccountRevision();
      const answer = await promptAction.showDialog({ title: S.logout(), message: S.settingsSignOutPrompt(),
        buttons: [{ text: S.cancel(), color: $r('app.color.accent') }, { text: S.logout(), color: $r('app.color.danger') }] });
      if (answer.index !== 1 || Router.currentName() !== 'settings') { return; }
      cfg.assertRevision(revision);
      await UserService.logout();
    } catch (e) {
      await promptAction.showDialog({ title: S.logoutFailed(), message: (e as Error).message,
        buttons: [{ text: S.understood(), color: $r('app.color.accent') }] });
    } finally { this.logoutBusy = false; }
  }
}


@Component
export struct SettingsDetail {
  @Prop section: string = '';
  @StorageProp('uiStatusTopPx') statusTopPx: number = 0;
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @Prop accountConfigured: boolean = false;
  onNavigate: (route: string) => void = (route: string) => { Router.push(route, undefined); };

  @State versionName: string = '';
  @State backupState: string = '';
  @State lockState: string = '';

  aboutToAppear(): void {
    if (this.section === 'settings-about') {
      bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)
        .then((info: bundleManager.BundleInfo) => { this.versionName = info.versionName; })
        .catch(() => {});
    }
    this.refreshStatus();
  }

  private refreshStatus(): void {
    if (this.section === 'settings-data') {
      LocalBackup.enabled().then((enabled: boolean) => {
        this.backupState = enabled ? S.settingsBackupOn() : S.settingsBackupOff();
      }).catch(() => { this.backupState = ''; });
    }
    if (this.section === 'settings-security') {
      const mode = AppLock.mode();
      this.lockState = mode === 'device' ? S.deviceAuthentication() : (mode === 'pin' ? S.lockPin() :
        (mode === 'password' ? S.password() : S.settingsLockOff()));
    }
  }

  @Builder
  private linkRow(label: string, key: string) {
    SettingRow({ label: label, onTap: () => { openSettingsLink(getContext(this) as common.UIAbilityContext, key); } })
  }

  @Builder
  private hint(text: string) {
    Text(text).fontSize(14).fontColor($r('sys.color.ohos_id_color_secondary'))
      .width('100%').padding({ left: 14, right: 14, bottom: 6 })
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        if (this.section === 'settings-data') {
          if (!this.accountConfigured) { this.hint(S.settingsOfflineHint()) }
          Column() {
            SettingRow({ label: S.import(), onTap: () => { this.onNavigate('import'); } })
            SettingRow({ label: S.export(), onTap: () => { this.onNavigate('export'); } })
            SettingRow({ label: S.duplicateCodes(), onTap: () => { this.onNavigate('duplicates'); } })
          }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          Column() {
            SettingRow({ label: S.localBackups(), detail: this.backupState,
              onTap: () => { this.onNavigate('local-backups'); } })
          }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          this.hint(S.settingsBackupHint())
        } else if (this.section === 'settings-security') {
          Column() {
            SettingRow({ label: S.appLock(), detail: this.lockState, onTap: () => { this.onNavigate('app-lock'); } })
          }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          this.hint(S.settingsLockHint())
          if (this.accountConfigured) {
            Column() {
              SettingRow({ label: S.emailVerification(), onTap: () => { this.onNavigate('account-mfa'); } })
              SettingRow({ label: S.passkeys(), onTap: () => { this.onNavigate('account-passkeys'); } })
              SettingRow({ label: S.activeSessions(), onTap: () => { this.onNavigate('account-sessions'); } })
            }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          } else {
            SectionTitle({ title: S.settingsOfflineTitle() })
            Column() {
              SettingRow({ label: S.login(), detail: S.settingsLoginHint(), onTap: () => { Router.goToOnboardingRoot(); } })
              SettingRow({ label: S.localBackups(), onTap: () => { this.onNavigate('local-backups'); } })
            }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          }
        } else if (this.section === 'settings-account' && this.accountConfigured) {
          Column() {
            SettingRow({ label: S.changeEmail(), detail: Configuration.instance.getEmail() ?? '',
              onTap: () => { this.onNavigate('account-email'); } })
            SettingRow({ label: S.changePassword(), onTap: () => { this.onNavigate('account-password'); } })
            SettingRow({ label: S.recoveryKeyTitle(), onTap: () => { this.onNavigate('account-recovery'); } })
          }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          Column() {
            SettingRow({ label: S.deleteAccount(), color: $r('app.color.danger'),
              onTap: () => { this.onNavigate('account-delete'); } })
          }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
        } else if (this.section === 'settings-appearance') {
          AppearanceSettings()
          if (supportsLauncherIcons()) {
            Column() {
              SettingRow({ label: S.launcherChoice(), onTap: () => { this.onNavigate('settings-launcher'); } })
            }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          }
        } else if (this.section === 'settings-launcher' && supportsLauncherIcons()) {
          LauncherSettings()
        } else if (this.section === 'settings-watch') {
          WatchSettings()
        } else if (this.section === 'settings-websites') {
          WebsiteSettings()
        } else if (this.section === 'settings-tags') {
          TagOrderSettings()
        } else if (this.section === 'settings-support') {
          SectionTitle({ title: S.faq() })
          Column({ space: 10 }) {
            Text(S.settingsOfflineFAQ()).fontWeight(FontWeight.Medium).width('100%')
            Text(S.settingsRestoreHelp()).fontSize(14).width('100%').fontColor($r('sys.color.ohos_id_color_secondary'))
            Divider()
            Text(S.settingsTimeFAQ()).fontWeight(FontWeight.Medium).width('100%')
            Text(S.settingsTimeHelp()).fontSize(14).width('100%').fontColor($r('sys.color.ohos_id_color_secondary'))
          }.width('100%').padding(16).backgroundColor($r('app.color.surface')).borderRadius(20)
          Column() {
            this.linkRow(S.faq(), 'faq')
            this.linkRow(S.settingsSuggest(), 'suggest')
            this.linkRow(S.settingsFeedback(), 'report')
          }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          this.hint(S.settingsFeedbackInfo())
          this.hint(S.settingsPublicHint())
        } else if (this.section === 'settings-about') {
          Image($r('app.media.ente_auth')).width(80).height(80).borderRadius(20).margin({ top: 14 })
          Text(S.appName()).fontSize(26).fontWeight(FontWeight.Bold)
          if (this.versionName) {
            Text(S.version() + ' ' + this.versionName).fontSize(14).fontColor($r('sys.color.ohos_id_color_secondary'))
          }
          Text(S.unofficialPort()).fontSize(14).textAlign(TextAlign.Center).margin({ bottom: 8 })
          Column() {
            this.linkRow(S.settingsRelease(), 'releases')
            this.linkRow(S.github(), 'project')
            this.linkRow(S.settingsNotices(), 'notices')
          }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
          Column() {
            this.linkRow(S.settingsUpstream(), 'upstream')
            this.linkRow(S.privacyPolicy(), 'privacy')
            this.linkRow(S.terms(), 'terms')
          }.backgroundColor($r('app.color.surface')).borderRadius(20).clip(true)
        }
      }.width('100%').constraintSize({ maxWidth: 720 }).padding(16)
    }.height('100%').width('100%').align(Alignment.Top).scrollBar(BarState.Off)
      .padding({ top: 56 + this.getUIContext().px2vp(this.statusTopPx), bottom: this.getUIContext().px2vp(this.bottomPx) })
    .onVisibleAreaChange([0.0], (visible: boolean) => { if (visible) { this.refreshStatus(); } })
  }
}

@Component
struct SectionTitle {
  @Prop title: string = '';
  build() {
    Text(this.title).fontSize(14).fontWeight(FontWeight.Medium)
      .fontColor($r('sys.color.ohos_id_color_secondary')).width('100%').padding({ left: 16, top: 12 })
  }
}

@Component
struct SettingRow {
  @Prop label: string = '';
  @Prop detail: string = '';
  @Prop color: ResourceColor = $r('sys.color.ohos_id_color_primary');
  @Prop rowEnabled: boolean = true;
  onTap: () => void = () => {};
  build() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(this.label).fontSize(16).fontColor(this.color).width('100%')
          if (this.detail.length > 0) {
            Text(this.detail).fontSize(13).fontColor($r('sys.color.ohos_id_color_secondary')).width('100%')
          }
        }.layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16)
          .fontColor([$r('sys.color.ohos_id_color_tertiary')])
      }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
    }.width('100%').constraintSize({ minHeight: 56 }).backgroundColor(Color.Transparent)
      .enabled(this.rowEnabled).onClick(() => { this.onTap(); })
  }
}

@Component
struct SettingToggle {
  @Prop label: string = '';
  @Prop detail: string = '';
  /**
   * The VALUE IS THE PARENT'S. This used to be `initValue: boolean` copied into a
   * local `@State` in `aboutToAppear()`. The parent loads the persisted value
   * ASYNCHRONOUSLY, so the copy always happened first and captured the default
   * `false`; when the real value arrived there was no path to the child. The
   * switch therefore always rendered OFF and could never reflect the stored
   * preference (finding T).
   *
   * `@Prop` makes it a one-way reactive input: when the parent's state changes,
   * this re-renders. There is no second copy to drift.
   */
  @Prop value: boolean = false;
  @Prop toggleEnabled: boolean = true;
  onChange: (v: boolean) => void = (v: boolean) => {
  };

  build() {
    Row() {
      Column({ space: 4 }) {
        Text(this.label).fontSize(16).width('100%')
        if (this.detail) {
          Text(this.detail).fontSize(13).fontColor($r('sys.color.ohos_id_color_secondary')).width('100%')
        }
      }.layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.value })
        .accessibilityText(this.label).enabled(this.toggleEnabled)
        .onChange((v: boolean) => {
          if (!this.toggleEnabled || v === this.value) {
            return;
          }
          this.onChange(v);
        })
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }
}


@Component
struct CodePreference {
  @Prop kind: string = '';
  @Prop label: string = '';
  @Prop detail: string = '';
  @State value: boolean = false;
  @State busy: boolean = true;

  aboutToAppear(): void { this.load(); }

  private async load(): Promise<void> {
    try {
      if (this.kind === 'icons') { this.value = await PreferenceService.shouldShowLargeIcons(); }
      else if (this.kind === 'focus') { this.value = await PreferenceService.shouldAutoFocusOnSearchBar(); }
      else { this.value = await PreferenceService.shouldMinimizeOnCopy(); }
      this.busy = false;
    } catch (_error) { Toast.show(S.settingsSaveFailed()); }
  }

  private async change(next: boolean): Promise<void> {
    if (this.busy || this.value === next) { return; }
    const previous = this.value;
    this.value = next;
    this.busy = true;
    try {
      if (this.kind === 'icons') { await PreferenceService.setShouldShowLargeIcons(next); }
      else if (this.kind === 'focus') { await PreferenceService.setShouldAutoFocusOnSearchBar(next); }
      else { await PreferenceService.setShouldMinimizeOnCopy(next); }
    } catch (_error) {
      this.value = previous;
      Toast.show(S.settingsSaveFailed());
    } finally { this.busy = false; }
  }

  build() {
    SettingToggle({ label: this.label, detail: this.detail, value: this.value, toggleEnabled: !this.busy,
      onChange: (next: boolean) => { this.change(next); } })
  }
}
