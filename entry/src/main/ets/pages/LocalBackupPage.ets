import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { LocalBackup } from '../services/LocalBackup';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import {
  BusyButton,
  CalloutBanner,
  FormFieldLabel,
  GhostActionButton,
  InsetDivider,
  PageHeader,
  SecondaryButton,
} from '../components/NativeControls';
import { Router } from './Router';
import { LayoutMetrics, Radius, Space, TypeScale } from '../theme/DesignTokens';

@Component
export struct LocalBackupPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State uri: string = '';
  private download: boolean = false;
  private folderPicker: boolean = deviceInfo.deviceType !== 'phone' &&
    canIUse('SystemCapability.FileManagement.UserFileService.FolderSelection');
  @State password: string = '';
  @State confirm: string = '';
  @State backupEnabled: boolean = false;
  @State busy: boolean = true;

  aboutToAppear(): void { this.refresh(); }

  private async refresh(): Promise<void> {
    try {
      this.uri = await LocalBackup.directory();
      this.download = await LocalBackup.usesDownloadDirectory();
      this.backupEnabled = await LocalBackup.enabled();
    } catch (_error) { Toast.show(S.settingsSaveFailed()); }
    finally { this.busy = false; }
  }

  private async execute(action: string): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try {
      if (action === 'pick' || action === 'download') {
        const selector = new picker.DocumentViewPicker(getContext(this) as common.UIAbilityContext);
        const download = action === 'download';
        const uris = download ? await selector.save({ pickerMode: picker.DocumentPickerMode.DOWNLOAD }) :
          await selector.select({ selectMode: picker.DocumentSelectMode.FOLDER, maxSelectNumber: 1 });
        if (uris.length) { this.uri = uris[0]; this.download = download; }
      } else if (action === 'save') {
        if (!this.password || this.password !== this.confirm) { Toast.show(S.passwordsDoNotMatch()); return; }
        await LocalBackup.configure(this.uri, this.password, this.download);
        this.password = ''; this.confirm = ''; this.backupEnabled = true;
      } else if (action === 'disable') {
        await LocalBackup.disable(); this.backupEnabled = false; this.uri = '';
      } else { await LocalBackup.run(true); Toast.show(S.backupSaved()); }
    } catch (_error) { Toast.show(S.backupFailed()); }
    finally { this.busy = false; }
  }

  build() {
    Column() {
      PageHeader({
        title: S.localBackups(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column({ space: Space.md }) {
          // Live status header card
          Column({ space: 10 }) {
            Row({ space: 12 }) {
              Stack() {
                SymbolGlyph($r('sys.symbol.externaldrive_badge_lock_fill'))
                  .fontSize(20)
                  .fontColor([this.backupEnabled ? $r('app.color.success') : $r('app.color.text_secondary')])
              }
              .width(40)
              .height(40)
              .borderRadius(12)
              .backgroundColor(this.backupEnabled ? $r('app.color.success_surface') : $r('app.color.surface_secondary'))

              Column({ space: 2 }) {
                Text(this.backupEnabled ? S.backupStatusActive() : S.backupStatusInactive())
                  .fontSize(16)
                  .fontWeight(600)
                  .fontColor($r('app.color.text_primary'))
                Text(S.backupDescription())
                  .fontSize(13)
                  .lineHeight(18)
                  .fontColor($r('app.color.text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)

            if (this.uri) {
              InsetDivider({ insetStart: 0, insetEnd: 0 })
              Column({ space: 4 }) {
                Text(S.backupFolderSelected())
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text_secondary'))
                Text(this.uri)
                  .fontSize(12)
                  .fontColor($r('app.color.text_tertiary'))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          // Folder selection
          Column({ space: 10 }) {
            if (this.folderPicker) {
              SecondaryButton({
                label: S.backupDirectory(),
                elevated: true,
                buttonEnabled: !this.busy,
                onAction: () => { this.execute('pick'); },
              })
            }
            SecondaryButton({
              label: S.backupDownload(),
              elevated: true,
              buttonEnabled: !this.busy,
              onAction: () => { this.execute('download'); },
            })
          }
          .width('100%')

          // Encryption password setup
          Column() {
            FormFieldLabel({ label: S.password(), topMargin: 0 })
            TextInput({ text: this.password, placeholder: S.password() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Password)
              .enabled(!this.busy)
              .onChange((v: string) => { this.password = v; })

            FormFieldLabel({ label: S.confirmPassword(), topMargin: 14 })
            TextInput({ text: this.confirm, placeholder: S.confirmPassword() })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.Password)
              .enabled(!this.busy)
              .onChange((v: string) => { this.confirm = v; })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          CalloutBanner({
            message: S.settingsBackupHint(),
            tone: 'info',
            symbol: $r('sys.symbol.info_circle'),
          })

          BusyButton({
            label: S.save(),
            busy: this.busy,
            buttonEnabled: !!this.uri && !!this.password,
            onAction: () => { this.execute('save'); },
          })

          if (this.backupEnabled) {
            SecondaryButton({
              label: S.backupNow(),
              elevated: true,
              buttonEnabled: !this.busy,
              onAction: () => { this.execute('now'); },
            })
            GhostActionButton({
              label: S.disableBackup(),
              destructive: true,
              buttonEnabled: !this.busy,
              onAction: () => { this.execute('disable'); },
            })
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
        .padding({
          left: LayoutMetrics.pageGutter,
          right: LayoutMetrics.pageGutter,
          top: Space.xs,
          bottom: Space.xl + this.getUIContext().px2vp(this.bottomPx),
        })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page'))
  }
}
