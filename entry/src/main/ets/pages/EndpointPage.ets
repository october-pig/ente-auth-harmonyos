import { url } from '@kit.ArkTS';
import { Configuration } from '../account/Configuration';
import { DEFAULT_ENDPOINT } from '../network/HttpClient';
import { BusyButton, FormFieldLabel, PageHeader } from '../components/NativeControls';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import { Router } from './Router';
import { LayoutMetrics, Radius, Space } from '../theme/DesignTokens';

@Component
export struct EndpointPage {
  @StorageProp('uiNavigationBottomPx') bottomPx: number = 0;
  @State address: string = Configuration.instance.getHttpEndpoint();
  @State busy: boolean = false;

  private async save(): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    try {
      const endpoint = new url.URL(this.address.trim() || DEFAULT_ENDPOINT);
      if (endpoint.protocol !== 'https:' || !endpoint.hostname || endpoint.username || endpoint.password ||
        endpoint.search || endpoint.hash) { throw new Error('Invalid HTTPS endpoint'); }
      await Configuration.instance.setEndpoint(endpoint.toString().replace(/\/+$/, ''));
      Router.back();
    } catch (_error) { Toast.show(S.endpointFailed()); }
    finally { this.busy = false; }
  }

  build() {
    Column() {
      PageHeader({
        title: S.serverEndpoint(),
        backEnabled: !this.busy,
        onBack: () => { Router.back(); },
      })

      Scroll() {
        Column({ space: Space.md }) {
          Column() {
            FormFieldLabel({ label: S.serverEndpoint(), topMargin: 0 })
            TextInput({ text: this.address, placeholder: DEFAULT_ENDPOINT })
              .height(LayoutMetrics.inputHeight)
              .borderRadius(Radius.control)
              .backgroundColor($r('app.color.surface_secondary'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_tertiary'))
              .type(InputType.URL)
              .enabled(!this.busy)
              .onChange((value: string) => { this.address = value; })
              .onSubmit(() => { this.save(); })

            Text(S.endpointHint())
              .fontSize(12)
              .lineHeight(18)
              .fontColor($r('app.color.text_tertiary'))
              .width('100%')
              .margin({ top: 10 })
          }
          .width('100%')
          .padding(Space.md)
          .borderRadius(Radius.group)
          .backgroundColor($r('app.color.surface'))

          BusyButton({
            label: S.save(),
            busy: this.busy,
            onAction: () => { this.save(); },
          })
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
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page'))
  }
}
