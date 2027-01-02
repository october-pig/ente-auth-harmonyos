/**
 * ScannerPage — QR scanning via Scan Kit (system default UI), mirroring the
 * upstream `ui/scanner_page.dart` outcome: parse otpauth:// → add code;
 * Google Authenticator migration URIs are collected before import.
 */
import { BusyButton, EmptyStateView, PageHeader } from '../components/NativeControls';
import { scanBarcode } from '@kit.ScanKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Code } from '../models/Code';
import { Router, addCodeFromScan } from './Router.ets';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import { ImportService } from '../services/ImportService';
import { AuthenticatorService } from '../services/AuthenticatorService';
import { GoogleAuthImport, GoogleMigrationTracker } from '../services/GoogleAuthImport';
import { Space } from '../theme/DesignTokens';

@Component
export struct ScannerPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State scanning: boolean = false;

  private tracker: GoogleMigrationTracker = new GoogleMigrationTracker();
  private visible: boolean = false;
  @State progress: string = '';

  aboutToDisappear(): void { this.visible = false; }

  aboutToAppear(): void {
    this.visible = true;
    this.startScan();
  }

  private async startScan(): Promise<void> {
    if (this.scanning) {
      return;
    }
    this.scanning = true;
    let scanned = false;
    const options: scanBarcode.ScanOptions = {
      enableMultiMode: false,
      enableAlbum: true,
    };
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const result: scanBarcode.ScanResult = await new Promise<scanBarcode.ScanResult>((resolve, reject) => {
        scanBarcode.startScanForResult(context, options, (err: BusinessError, value: scanBarcode.ScanResult) => {
          if (err) {
            reject(err as Error);
            return;
          }
          resolve(value);
        });
      });
      if (!this.visible) { return; }
      const value: string = result.originalValue;
      scanned = true;
      if (value.startsWith('otpauth-migration://offline')) {
        const codes = this.tracker.add(GoogleAuthImport.parseMigration(value));
        if (codes === undefined) {
          this.progress = S.googleBatch(`${this.tracker.received()}/${this.tracker.batchSize}`);
          return;
        }
        const count = await ImportService.saveImportedCodes(codes);
        if (count > 0) { AuthenticatorService.instance.onlineSync(); }
        Toast.show(S.importedCount(count));
      } else {
        if (this.tracker.received() > 0) { throw new Error('Different export'); }
        await addCodeFromScan(Code.fromOTPAuthUrl(value), false);
      }
      if (this.visible) { Router.back(); }
    } catch (_error) {
      if (scanned && this.visible) { Toast.show(S.invalidQRCode()); }
      if (this.visible) {
        this.progress = this.tracker.received() > 0 ?
          S.googleBatch(`${this.tracker.received()}/${this.tracker.batchSize}`) : S.scanACode();
      }
    } finally {
      this.scanning = false;
    }
  }

  build() {
    Column() {
      PageHeader({ title: S.scan(), onBack: () => { Router.back(); } })

      Column({ space: Space.md }) {
        EmptyStateView({
          symbol: $r('sys.symbol.qrcode'),
          title: S.scanACode(),
          message: this.progress && this.progress !== S.scanACode() ? this.progress : '',
          accentTone: true,
        })
        if (this.scanning) {
          LoadingProgress().width(36).height(36).color($r('app.color.accent'))
        } else {
          BusyButton({
            label: S.scan(),
            busy: false,
            onAction: () => { this.startScan(); },
          })
            .constraintSize({ maxWidth: 240 })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding({
        left: Space.xl,
        right: Space.xl,
        bottom: Space.xl + this.getUIContext().px2vp(this.bottomPx),
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page'))
  }
}
