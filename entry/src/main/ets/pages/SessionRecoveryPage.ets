import { Router } from './Router.ets';
import { LoginModeParam } from './PageParams.ets';
import { UserService } from '../account/UserService';
import { S } from '../app/AppStrings';
import {
  BusyButton,
  CalloutBanner,
  GhostActionButton,
  SecondaryButton,
} from '../components/NativeControls';
import { LayoutMetrics, Space } from '../theme/DesignTokens';

@Component
export struct SessionRecoveryPage {
  @StorageProp('uiStatusTopPx') statusTopPx: number = 0;
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State busy: boolean = false;
  @State error: string = '';

  build() {
    Column() {
      Column({ space: Space.md }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.exclamationmark_shield_fill'))
            .fontSize(32)
            .fontColor([$r('app.color.warning')])
        }
        .width(64)
        .height(64)
        .borderRadius(20)
        .backgroundColor($r('app.color.warning_surface'))
        .margin({ bottom: 4 })

        Text(S.sessionRecoveryTitle())
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .textAlign(TextAlign.Center)

        Text(S.sessionRecoveryBody())
          .fontSize(15)
          .lineHeight(22)
          .fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)

        if (this.error.length > 0) {
          CalloutBanner({
            message: this.error,
            tone: 'danger',
            symbol: $r('sys.symbol.exclamationmark_triangle'),
          })
        }

        Column({ space: 10 }) {
          BusyButton({
            label: S.signInOriginalAccount(),
            busy: false,
            buttonEnabled: !this.busy,
            onAction: () => {
              Router.push('login-email', new LoginModeParam(false));
            },
          })
          SecondaryButton({
            label: S.exportBackup(),
            elevated: true,
            buttonEnabled: !this.busy,
            onAction: () => { Router.push('export', undefined); },
          })
          GhostActionButton({
            label: S.logout(),
            destructive: true,
            buttonEnabled: !this.busy,
            onAction: () => { this.logout(); },
          })
        }
        .width('100%')
        .margin({ top: Space.sm })
      }
      .width('100%')
      .constraintSize({ maxWidth: LayoutMetrics.formMaxWidth })
      .alignItems(HorizontalAlign.Center)
    }
    .padding({
      left: Space.xl,
      right: Space.xl,
      top: this.getUIContext().px2vp(this.statusTopPx) + Space.lg,
      bottom: this.getUIContext().px2vp(this.bottomPx) + Space.lg,
    })
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.page'))
  }

  private async logout(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try { await UserService.logout(); }
    catch (e) { this.error = (e as Error).message; }
    finally { this.busy = false; }
  }
}
