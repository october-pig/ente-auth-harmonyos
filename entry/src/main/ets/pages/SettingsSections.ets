/** Search and native HarmonyOS-style destinations for account and app settings. */
import { common, bundleManager } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { Configuration } from '../account/Configuration';
import { LocalBackup } from '../services/LocalBackup';
import { AppLock } from '../services/AppLock';
import { WebsiteIcons } from '../services/WebsiteIcons';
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
import { CalloutBanner, EmptyStateView, InsetDivider, SectionHeader } from '../components/NativeControls';
import { issuerMonogram, LayoutMetrics, Radius, Space, TypeScale } from '../theme/DesignTokens';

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
  @State logoutBusy: boolean = false;
  @State hideCodes: boolean = false;
  @State hideCodesDraft: boolean = false;
  @State hideCodesSaving: boolean = false;
  @State lockSummary: string = '';
  @State backupSummary: string = '';
  @State versionName: string = '';

  private results(): Array<string[]> {
    const items: string[][] = [
      [S.security(), 'settings-security'], [S.data(), 'settings-data'], [S.appearance(), 'settings-appearance'],
      [S.hideCodes(), 'hide-codes'], [S.appLock(), 'app-lock'], [S.language(), 'settings-appearance'],
      [S.theme(), 'settings-appearance'], [S.compactLayout(), 'settings-appearance'],
      [S.import(), 'import'], [S.export(), 'export'], [S.localBackups(), 'local-backups'],
      [S.duplicateCodes(), 'duplicates'], [S.about(), 'settings-about'],
      [S.showLargeIcons(), 'icons'], [S.autoFocusSearch(), 'focus'], [S.tagOrder(), 'settings-tags'],
      [S.watchCheck(), 'settings-watch'], [S.websiteIcons(), 'settings-websites'], [S.websiteTitle(), 'settings-websites'],
      [S.support(), 'settings-support'], [S.faq(), 'faq'], [S.settingsFeedback(), 'settings-support'],
      [S.settingsSuggest(), 'settings-support'], [S.settingsRelease(), 'releases'], [S.settingsNotices(), 'notices'],
      [S.github(), 'project'], [S.privacyPolicy(), 'privacy'], [S.terms(), 'terms'], [S.version(), 'settings-about'],
    ];
    if (supportsLauncherIcons()) { items.push([S.launcherChoice(), 'settings-launcher']); }
    if (supportsMinimize()) { items.push([S.minimizeOnCopy(), 'minimize']); }
    if (this.accountConfigured) {
      items.push(
        [S.changeEmail(), 'account-email'], [S.changePassword(), 'account-password'],
        [S.recoveryKeyTitle(), 'account-recovery'], [S.emailVerification(), 'account-mfa'],
        [S.passkeys(), 'account-passkeys'], [S.deleteAccount(), 'account-delete'],
        [S.activeSessions(), 'account-sessions'], [S.accountSection(), 'settings-account'], [S.logout(), 'logout']
      );
    } else {
      items.push([S.serverEndpoint(), 'endpoint'], [S.login(), 'login']);
    }
    return items.filter((row: string[]) => row[0].toLowerCase().includes(this.query.trim().toLowerCase()));
  }

  aboutToAppear(): void {
    PreferenceService.shouldHideCodes().then((v) => {
      this.hideCodes = v;
      if (!this.hideCodesSaving) { this.hideCodesDraft = v; }
    });
    bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)
      .then((info: bundleManager.BundleInfo) => { this.versionName = info.versionName; })
      .catch(() => {});
    this.refreshSummaries();
  }

  private refreshSummaries(): void {
    const mode = AppLock.mode();
    this.lockSummary = mode === 'device' ? S.deviceAuthentication() :
      (mode === 'pin' ? S.lockPin() : (mode === 'password' ? S.password() : ''));
    LocalBackup.enabled().then((enabled: boolean) => {
      this.backupSummary = enabled ? S.settingsBackupOn() : '';
    }).catch(() => { this.backupSummary = ''; });
  }

  @Builder
  private HideCodesRow() {
    SettingToggle({
      label: S.hideCodes(),
      detail: S.settingsHideHint(),
      value: this.hideCodesDraft,
      toggleEnabled: !this.hideCodesSaving,
      onChange: async (v: boolean) => {
        if (this.hideCodesSaving || v === this.hideCodesDraft) {
          return;
        }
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
      Column() {
        Search({ value: this.query, placeholder: S.search() })
          .height(42)
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .placeholderColor($r('app.color.text_tertiary'))
          .textFont({ size: 15 })
          .placeholderFont({ size: 15 })
          .margin({ bottom: Space.md })
          .onChange((v: string) => { this.query = v; })

        if (this.query.trim()) {
          if (this.results().length === 0) {
            EmptyStateView({
              symbol: $r('sys.symbol.magnifyingglass'),
              title: S.noResult(),
            })
          } else {
            Column() {
              ForEach(this.results(), (item: string[], idx: number) => {
                Column() {
                  if (item[1] === 'hide-codes') {
                    this.HideCodesRow()
                  } else if (item[1] === 'icons' || item[1] === 'focus' || item[1] === 'minimize') {
                    CodePreference({ kind: item[1], label: item[0] })
                  } else {
                    SettingRow({
                      label: item[0],
                      color: item[1] === 'logout' || item[1] === 'account-delete'
                        ? $r('app.color.danger') : $r('app.color.text_primary'),
                      onTap: () => {
                        if (item[1] === 'logout') { this.logout(); }
                        else if (item[1] === 'login') { Router.goToOnboardingRoot(); }
                        else if (SETTINGS_LINKS.has(item[1])) {
                          openSettingsLink(getContext(this) as common.UIAbilityContext, item[1]);
                        } else { this.onNavigate(item[1]); }
                      },
                    })
                  }
                  if (idx < this.results().length - 1) {
                    InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
                  }
                }
              }, (item: string[]) => item[0])
            }
            .width('100%')
            .backgroundColor($r('app.color.surface'))
            .borderRadius(Radius.group)
            .clip(true)
          }
        } else {
          // Account header block
          if (this.accountConfigured) {
            AccountBannerRow({
              signedIn: true,
              title: Configuration.instance.getEmail() ?? S.accountSection(),
              subtitle: S.cloudAccountActive(),
              onTap: () => { this.onNavigate('settings-account'); },
            })
          } else {
            AccountBannerRow({
              signedIn: false,
              title: S.login(),
              subtitle: S.settingsLoginHint(),
              onTap: () => { Router.goToOnboardingRoot(); },
            })
          }

          // Primary preference categories
          SectionHeader({ title: S.preferencesGroup() })
          Column() {
            SettingRow({
              symbol: $r('sys.symbol.externaldrive'),
              label: S.data(),
              trailingValue: this.backupSummary,
              onTap: () => { this.onNavigate('settings-data'); },
            })
            InsetDivider({ insetStart: 50, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.lock_shield'),
              label: S.security(),
              trailingValue: this.lockSummary,
              onTap: () => { this.onNavigate('settings-security'); },
            })
            InsetDivider({ insetStart: 50, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.paintbrush'),
              label: S.appearance(),
              onTap: () => { this.onNavigate('settings-appearance'); },
            })
          }
          .width('100%')
          .borderRadius(Radius.group)
          .clip(true)
          .backgroundColor($r('app.color.surface'))

          // General authenticator behavior & tools
          SectionHeader({ title: S.general() })
          Column() {
            this.HideCodesRow()
            InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
            CodePreference({ kind: 'icons', label: S.showLargeIcons() })
            InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
            CodePreference({ kind: 'focus', label: S.autoFocusSearch() })
            if (supportsMinimize()) {
              InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
              CodePreference({ kind: 'minimize', label: S.minimizeOnCopy(), detail: S.settingsCopyHint() })
            }
            InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.link'),
              label: S.websiteTitle(),
              onTap: () => { this.onNavigate('settings-websites'); },
            })
            InsetDivider({ insetStart: 50, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.label'),
              label: S.tagOrder(),
              onTap: () => { this.onNavigate('settings-tags'); },
            })
            InsetDivider({ insetStart: 50, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.watch'),
              label: S.watchCheck(),
              onTap: () => { this.onNavigate('settings-watch'); },
            })
          }
          .width('100%')
          .borderRadius(Radius.group)
          .clip(true)
          .backgroundColor($r('app.color.surface'))

          // More & About
          SectionHeader({ title: S.settingsMoreGroup() })
          Column() {
            if (!this.accountConfigured) {
              SettingRow({
                symbol: $r('sys.symbol.cloud'),
                label: S.serverEndpoint(),
                onTap: () => { this.onNavigate('endpoint'); },
              })
              InsetDivider({ insetStart: 50, insetEnd: Space.md })
            }
            SettingRow({
              symbol: $r('sys.symbol.questionmark_circle'),
              label: S.support(),
              onTap: () => { this.onNavigate('settings-support'); },
            })
            InsetDivider({ insetStart: 50, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.info_circle'),
              label: S.about(),
              trailingValue: this.versionName ? `v${this.versionName}` : '',
              onTap: () => { this.onNavigate('settings-about'); },
            })
          }
          .width('100%')
          .borderRadius(Radius.group)
          .clip(true)
          .backgroundColor($r('app.color.surface'))

          if (this.accountConfigured) {
            Column() {
              SettingRow({
                symbol: $r('sys.symbol.arrow_right_to_line'),
                label: S.logout(),
                color: $r('app.color.danger'),
                iconColor: $r('app.color.danger'),
                showChevron: false,
                rowEnabled: !this.logoutBusy,
                onTap: () => { this.logout(); },
              })
            }
            .width('100%')
            .margin({ top: Space.lg })
            .borderRadius(Radius.group)
            .clip(true)
            .backgroundColor($r('app.color.surface'))
          }
        }

        Text(S.unofficialPort())
          .fontSize(12)
          .lineHeight(18)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
          .padding({ left: Space.md, right: Space.md, top: Space.lg, bottom: Space.lg })
      }
      .padding({ left: LayoutMetrics.pageGutter, right: LayoutMetrics.pageGutter, top: Space.xs, bottom: Space.md })
      .width('100%')
      .constraintSize({ maxWidth: LayoutMetrics.listMaxWidth })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .backgroundColor($r('app.color.page'))
    .padding({
      top: 56 + this.getUIContext().px2vp(this.statusTopPx),
      bottom: this.getUIContext().px2vp(this.bottomPx),
    })
    .onVisibleAreaChange([0.0], (visible: boolean) => { if (visible) { this.refreshSummaries(); } })
  }

  private async logout(): Promise<void> {
    if (this.logoutBusy) { return; }
    this.logoutBusy = true;
    try {
      const cfg = Configuration.instance;
      const revision = cfg.getAccountRevision();
      const answer = await promptAction.showDialog({
        title: S.logout(),
        message: S.settingsSignOutPrompt(),
        buttons: [
          { text: S.cancel(), color: $r('app.color.text_secondary') },
          { text: S.logout(), color: $r('app.color.danger') },
        ],
      });
      if (answer.index !== 1 || Router.currentName() !== 'settings') { return; }
      cfg.assertRevision(revision);
      await UserService.logout();
    } catch (e) {
      await promptAction.showDialog({
        title: S.logoutFailed(),
        message: (e as Error).message,
        buttons: [{ text: S.understood(), color: $r('app.color.accent') }],
      });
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
  private linkRow(label: string, key: string, isLast: boolean = false) {
    Column() {
      SettingRow({
        label: label,
        trailingSymbol: $r('sys.symbol.arrow_up_right'),
        onTap: () => { openSettingsLink(getContext(this) as common.UIAbilityContext, key); },
      })
      if (!isLast) {
        InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
      }
    }
  }

  @Builder
  private footerHint(text: string) {
    Text(text)
      .fontSize(TypeScale.caption)
      .lineHeight(19)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
      .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.xs })
  }

  build() {
    Scroll() {
      Column() {
        if (this.section === 'settings-data') {
          if (!this.accountConfigured) {
            CalloutBanner({
              message: S.settingsOfflineHint(),
              tone: 'warning',
              symbol: $r('sys.symbol.icloud_slash'),
            })
              .margin({ bottom: Space.md })
          }
          Column() {
            SettingRow({
              symbol: $r('sys.symbol.download'),
              label: S.import(),
              onTap: () => { this.onNavigate('import'); },
            })
            InsetDivider({ insetStart: 50, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.upload'),
              label: S.export(),
              onTap: () => { this.onNavigate('export'); },
            })
            InsetDivider({ insetStart: 50, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.square_grid_2x2'),
              label: S.duplicateCodes(),
              onTap: () => { this.onNavigate('duplicates'); },
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(Radius.group)
          .clip(true)

          SectionHeader({ title: S.localBackups() })
          Column() {
            SettingRow({
              symbol: $r('sys.symbol.externaldrive_badge_lock_fill'),
              label: S.localBackups(),
              trailingValue: this.backupState,
              onTap: () => { this.onNavigate('local-backups'); },
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(Radius.group)
          .clip(true)
          this.footerHint(S.settingsBackupHint())
        } else if (this.section === 'settings-security') {
          Column() {
            SettingRow({
              symbol: $r('sys.symbol.lock'),
              label: S.appLock(),
              trailingValue: this.lockState,
              onTap: () => { this.onNavigate('app-lock'); },
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(Radius.group)
          .clip(true)
          this.footerHint(S.settingsLockHint())

          if (this.accountConfigured) {
            SectionHeader({ title: S.accountSection() })
            Column() {
              SettingRow({
                symbol: $r('sys.symbol.envelope'),
                label: S.emailVerification(),
                onTap: () => { this.onNavigate('account-mfa'); },
              })
              InsetDivider({ insetStart: 50, insetEnd: Space.md })
              SettingRow({
                symbol: $r('sys.symbol.key_shield'),
                label: S.passkeys(),
                onTap: () => { this.onNavigate('account-passkeys'); },
              })
              InsetDivider({ insetStart: 50, insetEnd: Space.md })
              SettingRow({
                symbol: $r('sys.symbol.phone'),
                label: S.activeSessions(),
                onTap: () => { this.onNavigate('account-sessions'); },
              })
            }
            .width('100%')
            .backgroundColor($r('app.color.surface'))
            .borderRadius(Radius.group)
            .clip(true)
          } else {
            SectionHeader({ title: S.settingsOfflineTitle() })
            Column() {
              SettingRow({
                symbol: $r('sys.symbol.person'),
                label: S.login(),
                detail: S.settingsLoginHint(),
                color: $r('app.color.accent'),
                iconColor: $r('app.color.accent'),
                onTap: () => { Router.goToOnboardingRoot(); },
              })
              InsetDivider({ insetStart: 50, insetEnd: Space.md })
              SettingRow({
                symbol: $r('sys.symbol.externaldrive_badge_lock_fill'),
                label: S.localBackups(),
                onTap: () => { this.onNavigate('local-backups'); },
              })
            }
            .width('100%')
            .backgroundColor($r('app.color.surface'))
            .borderRadius(Radius.group)
            .clip(true)
          }
        } else if (this.section === 'settings-account' && this.accountConfigured) {
          Column() {
            SettingRow({
              symbol: $r('sys.symbol.envelope'),
              label: S.changeEmail(),
              trailingValue: Configuration.instance.getEmail() ?? '',
              onTap: () => { this.onNavigate('account-email'); },
            })
            InsetDivider({ insetStart: 50, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.key'),
              label: S.changePassword(),
              onTap: () => { this.onNavigate('account-password'); },
            })
            InsetDivider({ insetStart: 50, insetEnd: Space.md })
            SettingRow({
              symbol: $r('sys.symbol.key_shield'),
              label: S.recoveryKeyTitle(),
              onTap: () => { this.onNavigate('account-recovery'); },
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(Radius.group)
          .clip(true)

          Column() {
            SettingRow({
              symbol: $r('sys.symbol.trash'),
              label: S.deleteAccount(),
              color: $r('app.color.danger'),
              iconColor: $r('app.color.danger'),
              onTap: () => { this.onNavigate('account-delete'); },
            })
          }
          .width('100%')
          .margin({ top: Space.lg })
          .backgroundColor($r('app.color.surface'))
          .borderRadius(Radius.group)
          .clip(true)
        } else if (this.section === 'settings-appearance') {
          AppearanceSettings()
          if (supportsLauncherIcons()) {
            Column() {
              SettingRow({
                symbol: $r('sys.symbol.square_grid_2x2'),
                label: S.launcherChoice(),
                onTap: () => { this.onNavigate('settings-launcher'); },
              })
            }
            .width('100%')
            .margin({ top: Space.md })
            .backgroundColor($r('app.color.surface'))
            .borderRadius(Radius.group)
            .clip(true)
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
          SectionHeader({ title: S.faq(), topPadding: 4 })
          Column({ space: 12 }) {
            Column({ space: 6 }) {
              Text(S.settingsOfflineFAQ())
                .fontSize(15)
                .fontWeight(600)
                .fontColor($r('app.color.text_primary'))
                .width('100%')
              Text(S.settingsRestoreHelp())
                .fontSize(14)
                .lineHeight(20)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
            }
            .width('100%')

            InsetDivider({ insetStart: 0, insetEnd: 0 })

            Column({ space: 6 }) {
              Text(S.settingsTimeFAQ())
                .fontSize(15)
                .fontWeight(600)
                .fontColor($r('app.color.text_primary'))
                .width('100%')
              Text(S.settingsTimeHelp())
                .fontSize(14)
                .lineHeight(20)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
            }
            .width('100%')
          }
          .width('100%')
          .padding(Space.md)
          .backgroundColor($r('app.color.surface'))
          .borderRadius(Radius.group)

          Column() {
            this.linkRow(S.faq(), 'faq')
            this.linkRow(S.settingsSuggest(), 'suggest')
            this.linkRow(S.settingsFeedback(), 'report', true)
          }
          .width('100%')
          .margin({ top: Space.md })
          .backgroundColor($r('app.color.surface'))
          .borderRadius(Radius.group)
          .clip(true)

          this.footerHint(S.settingsFeedbackInfo())
          CalloutBanner({
            message: S.settingsPublicHint(),
            tone: 'warning',
            symbol: $r('sys.symbol.exclamationmark_triangle'),
          })
            .margin({ top: Space.xs })
        } else if (this.section === 'settings-about') {
          Column({ space: 8 }) {
            Image($r('app.media.ente_auth'))
              .width(72)
              .height(72)
              .borderRadius(18)
              .shadow({ radius: 14, color: '#18000000', offsetY: 4 })
              .margin({ top: Space.sm, bottom: 4 })
            Text(S.appName())
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            if (this.versionName) {
              Text(`${S.version()} ${this.versionName}`)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_secondary'))
                .fontFeature('"tnum" 1')
            }
            Text(S.unofficialPort())
              .fontSize(13)
              .lineHeight(19)
              .fontColor($r('app.color.text_secondary'))
              .textAlign(TextAlign.Center)
              .padding({ left: Space.md, right: Space.md, top: 4, bottom: Space.md })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)

          Column() {
            this.linkRow(S.settingsRelease(), 'releases')
            this.linkRow(S.github(), 'project')
            this.linkRow(S.settingsNotices(), 'notices', true)
          }
          .width('100%')
          .backgroundColor($r('app.color.surface'))
          .borderRadius(Radius.group)
          .clip(true)

          Column() {
            this.linkRow(S.settingsUpstream(), 'upstream')
            this.linkRow(S.privacyPolicy(), 'privacy')
            this.linkRow(S.terms(), 'terms', true)
          }
          .width('100%')
          .margin({ top: Space.md })
          .backgroundColor($r('app.color.surface'))
          .borderRadius(Radius.group)
          .clip(true)
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: LayoutMetrics.listMaxWidth })
      .padding({ left: LayoutMetrics.pageGutter, right: LayoutMetrics.pageGutter, top: Space.xs, bottom: Space.xl })
    }
    .height('100%')
    .width('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .backgroundColor($r('app.color.page'))
    .padding({
      top: 56 + this.getUIContext().px2vp(this.statusTopPx),
      bottom: this.getUIContext().px2vp(this.bottomPx),
    })
    .onVisibleAreaChange([0.0], (visible: boolean) => { if (visible) { this.refreshStatus(); } })
  }
}

@Component
struct AccountBannerRow {
  @Prop signedIn: boolean = false;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 14 }) {
        Stack() {
          if (this.signedIn) {
            Text(issuerMonogram(this.title))
              .fontSize(18)
              .fontWeight(600)
              .fontColor($r('app.color.accent'))
          } else {
            SymbolGlyph($r('sys.symbol.person'))
              .fontSize(20)
              .fontColor([$r('app.color.accent')])
          }
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor($r('app.color.accent_surface'))

        Column({ space: 3 }) {
          Text(this.title)
            .fontSize(16)
            .fontWeight(600)
            .fontColor(this.signedIn ? $r('app.color.text_primary') : $r('app.color.accent'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(13)
              .lineHeight(18)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(15)
          .fontColor([$r('app.color.text_tertiary')])
      }
      .width('100%')
      .padding({ left: Space.md, right: Space.md, top: 14, bottom: 14 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .borderRadius(Radius.group)
    .clip(true)
    .backgroundColor($r('app.color.surface'))
    .onClick(() => { this.onTap(); })
  }
}

@Component
struct SettingRow {
  @Prop symbol: Resource | undefined = undefined;
  @Prop label: string = '';
  @Prop detail: string = '';
  @Prop trailingValue: string = '';
  @Prop color: ResourceColor = $r('app.color.text_primary');
  @Prop iconColor: ResourceColor = $r('app.color.text_secondary');
  @Prop showChevron: boolean = true;
  @Prop trailingSymbol: Resource = $r('sys.symbol.chevron_right');
  @Prop rowEnabled: boolean = true;
  onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        if (this.symbol !== undefined) {
          SymbolGlyph(this.symbol)
            .fontSize(19)
            .fontColor([this.iconColor])
            .width(22)
        }
        Column({ space: 3 }) {
          Text(this.label)
            .fontSize(TypeScale.body)
            .fontColor(this.color)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (this.detail.length > 0) {
            Text(this.detail)
              .fontSize(TypeScale.caption)
              .lineHeight(18)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.trailingValue.length > 0) {
          Text(this.trailingValue)
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 150 })
        }
        if (this.showChevron) {
          SymbolGlyph(this.trailingSymbol)
            .fontSize(14)
            .fontColor([$r('app.color.text_tertiary')])
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: Space.md, right: Space.md, top: 14, bottom: 14 })
    }
    .width('100%')
    .constraintSize({ minHeight: LayoutMetrics.rowMinHeight })
    .backgroundColor(Color.Transparent)
    .enabled(this.rowEnabled)
    .opacity(this.rowEnabled ? 1 : 0.45)
    .onClick(() => { this.onTap(); })
  }
}

@Component
struct SettingToggle {
  @Prop label: string = '';
  @Prop detail: string = '';
  @Prop value: boolean = false;
  @Prop toggleEnabled: boolean = true;
  onChange: (v: boolean) => void = (v: boolean) => {
  };

  build() {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text(this.label)
          .fontSize(TypeScale.body)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
        if (this.detail) {
          Text(this.detail)
            .fontSize(TypeScale.caption)
            .lineHeight(18)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.value })
        .selectedColor($r('app.color.accent_fill'))
        .accessibilityText(this.label)
        .enabled(this.toggleEnabled)
        .onChange((v: boolean) => {
          if (!this.toggleEnabled || v === this.value) {
            return;
          }
          this.onChange(v);
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: LayoutMetrics.rowMinHeight })
    .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })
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
    SettingToggle({
      label: this.label,
      detail: this.detail,
      value: this.value,
      toggleEnabled: !this.busy,
      onChange: (next: boolean) => { this.change(next); },
    })
  }
}
