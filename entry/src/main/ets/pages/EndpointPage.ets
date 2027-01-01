import { url } from '@kit.ArkTS';
import { Configuration } from '../account/Configuration';
import { DEFAULT_ENDPOINT } from '../network/HttpClient';
import { PageHeader } from '../components/NativeControls';
import { S } from '../app/AppStrings';
import { Toast } from '../utils/Toast';
import { Router } from './Router';

@Component
export struct EndpointPage {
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
    Column({ space: 16 }) {
      PageHeader({ title: S.serverEndpoint(), onBack: () => { Router.back(); } })
      TextInput({ text: this.address, placeholder: S.serverEndpoint() })
        .onChange((value: string) => { this.address = value; })
      Button(S.save()).enabled(!this.busy).onClick(() => { this.save(); })
    }.padding(16).width('100%').height('100%')
  }
}
