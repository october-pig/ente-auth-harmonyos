import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { LocalBackup } from '../services/LocalBackup';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import { PageHeader } from '../components/NativeControls';
import { Router } from './Router';

@Component
export struct LocalBackupPage {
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
    try { this.uri = await LocalBackup.directory(); this.download = await LocalBackup.usesDownloadDirectory(); this.backupEnabled = await LocalBackup.enabled(); }
    catch (_error) { Toast.show(S.settingsSaveFailed()); }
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
      PageHeader({ title: S.localBackups(), onBack: () => { Router.back(); } })
      Scroll() {
        Column({ space: 14 }) {
          Text(S.backupDescription())
          if (this.folderPicker) {
            Button(S.backupDirectory()).onClick(() => { this.execute('pick'); })
          }
          Button(S.backupDownload()).onClick(() => { this.execute('download'); })
          if (this.uri) { Text(this.uri).fontSize(13) }
          TextInput({ text: this.password, placeholder: S.password() }).type(InputType.Password)
            .onChange((v: string) => { this.password = v; })
          TextInput({ text: this.confirm, placeholder: S.confirmPassword() }).type(InputType.Password)
            .onChange((v: string) => { this.confirm = v; })
          Button(S.save()).enabled(!!this.uri && !!this.password).onClick(() => { this.execute('save'); })
          if (this.backupEnabled) {
            Button(S.backupNow()).onClick(() => { this.execute('now'); })
            Button(S.disableBackup()).onClick(() => { this.execute('disable'); })
          }
        }.width('100%').padding(20).enabled(!this.busy)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%')
  }
}
