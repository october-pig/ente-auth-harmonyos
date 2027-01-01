import { resourceManager } from '@kit.LocalizationKit';
import { util } from '@kit.ArkTS';
import { Toast } from '../utils/Toast';
import { WebsiteIcons } from '../services/WebsiteIcons';
import { websiteHost } from '../models/Websites';
import { S } from '../app/AppStrings';

export interface Brand {
  title: string;
  source: string;
  offset: number;
  length: number;
  color: string;
  aliases: string[];
}

export class BrandCatalog {
  private static catalog: Brand[] = [];
  private static lookup: Map<string, Brand> = new Map<string, Brand>();
  private static svg?: Uint8Array;
  private static encoder = new util.Base64Helper();

  static load(resources: resourceManager.ResourceManager): Brand[] {
    if (!BrandCatalog.svg) {
      const index = resources.getRawFileContentSync('brand-icons.json');
      const brands = JSON.parse(new util.TextDecoder().decodeWithStream(index)) as Brand[];
      BrandCatalog.svg = resources.getRawFileContentSync('brand-icons.bin');
      BrandCatalog.catalog = brands;
      for (const brand of brands) {
        for (const name of [brand.title].concat(brand.aliases)) {
          BrandCatalog.lookup.set(brand.source + '/' + BrandCatalog.id(name), brand);
        }
      }
    }
    return BrandCatalog.catalog;
  }

  static id(name: string): string { return name.replaceAll(' ', '').toLowerCase(); }

  static find(issuer: string, source: string, id: string): Brand | undefined {
    const key = BrandCatalog.id(id || issuer);
    if (id && source) { return BrandCatalog.lookup.get(source + '/' + key); }
    return BrandCatalog.lookup.get('customIcon/' + key) ?? BrandCatalog.lookup.get('simpleIcon/' + key);
  }

  static image(brand: Brand): string {
    if (!BrandCatalog.svg) { return ''; }
    return 'data:image/svg+xml;base64,' +
      BrandCatalog.encoder.encodeToStringSync(BrandCatalog.svg.subarray(brand.offset, brand.offset + brand.length));
  }
}

@Component
export struct BrandBadge {
  @Prop large: boolean = false;
  @Prop issuer: string = '';
  @Prop @Watch('refreshRemote') source: string = '';
  @Prop @Watch('refreshRemote') brandId: string = '';
  @StorageProp('websiteIcons') @Watch('refreshRemote') iconsAllowed: boolean = false;
  @State remote: string = '';
  private request: number = 0;

  aboutToAppear(): void { this.refreshRemote(); }
  aboutToDisappear(): void { this.request++; }

  private refreshRemote(): void {
    const id = ++this.request;
    this.remote = '';
    if (this.source !== 'website' || !this.iconsAllowed || !this.brandId) { return; }
    WebsiteIcons.load(this.brandId).then((uri: string) => {
      if (this.request === id && this.iconsAllowed && WebsiteIcons.enabled()) { this.remote = uri; }
    }).catch(() => {});
  }

  private brand(): Brand | undefined {
    BrandCatalog.load(getContext(this).resourceManager);
    return this.source === 'website' ? BrandCatalog.find(this.issuer, '', '') :
      BrandCatalog.find(this.issuer, this.source, this.brandId);
  }
  build() {
    if (this.remote && this.iconsAllowed) {
      Image(this.remote).width(this.large ? 42 : 26).height(this.large ? 42 : 26).margin({ right: 8 })
        .accessibilityText(this.issuer).onError(() => { this.remote = ''; })
    } else if (this.brand() !== undefined) {
      Image(BrandCatalog.image(this.brand() as Brand)).width(this.large ? 42 : 26).height(this.large ? 42 : 26).margin({ right: 8 })
        .accessibilityText(this.issuer)
    }
  }
}

@Component
export struct BrandPicker {
  onChoose: (source: string, id: string) => void = () => {};
  onClose: () => void = () => {};
  @State query: string = '';
  @State page: number = 0;
  private brands: Brand[] = [];
  @StorageProp('websiteIcons') iconsAllowed: boolean = false;
  @State fetching: boolean = false;
  @State preview: string = '';
  @State host: string = '';
  private request: number = 0;

  aboutToDisappear(): void { this.request++; }

  private async lookup(): Promise<void> {
    const host = websiteHost(this.query);
    if (!host || !this.iconsAllowed) { Toast.show(S.websiteBad()); return; }
    const id = ++this.request;
    this.fetching = true;
    try {
      const uri = await WebsiteIcons.load(host);
      if (this.request !== id || !this.iconsAllowed || !WebsiteIcons.enabled()) { return; }
      if (uri) { this.host = host; this.preview = uri; }
      else { Toast.show(S.websiteMissing()); }
    } finally { if (id === this.request) { this.fetching = false; } }
  }
  aboutToAppear(): void { this.brands = BrandCatalog.load(getContext(this).resourceManager); }
  private matches(): Brand[] {
    const query = BrandCatalog.id(this.query);
    return this.brands.filter((b: Brand) => BrandCatalog.id(b.title).includes(query) ||
      b.aliases.some((name: string) => BrandCatalog.id(name).includes(query)));
  }
  build() {
    Column({ space: 8 }) {
      Search({ placeholder: this.iconsAllowed ? S.websiteHint() : S.search(), value: this.query })
        .onChange((v: string) => {
          this.query = v; this.page = 0; this.request++; this.preview = ''; this.host = ''; this.fetching = false;
        })
      if (this.iconsAllowed && websiteHost(this.query)) {
        Row({ space: 8 }) {
          if (this.preview) { Image(this.preview).width(32).height(32) }
          Text(websiteHost(this.query)).layoutWeight(1).maxLines(2)
          if (this.preview) {
            Button(S.websiteUse()).onClick(() => { this.onChoose('website', this.host); })
          } else {
            Button(S.websiteFetch()).enabled(!this.fetching).onClick(() => { this.lookup(); })
          }
        }.width('100%')
      } else if (!this.iconsAllowed && websiteHost(this.query)) {
        Text(S.websiteDisabled()).fontSize(13).fontColor($r('sys.color.ohos_id_color_secondary'))
      }
      List() {
        ListItem() { Button(S.automaticBrand()).onClick(() => { this.onChoose('', ''); }) }
        ForEach(this.matches().slice(this.page * 40, (this.page + 1) * 40), (brand: Brand) => {
          ListItem() {
            Row({ space: 12 }) {
              Image(BrandCatalog.image(brand)).width(28).height(28)
              Text(brand.title)
            }.width('100%').padding(10).onClick(() => { this.onChoose(brand.source, BrandCatalog.id(brand.title)); })
          }
        }, (b: Brand) => b.source + b.title)
      }.layoutWeight(1).width('100%')
      Row({ space: 8 }) {
        Button(S.previousBrands()).enabled(this.page > 0).onClick(() => { this.page--; })
        Button(S.moreBrands()).enabled(this.matches().length > (this.page + 1) * 40).onClick(() => { this.page++; })
        Button(S.cancel()).onClick(() => { this.onClose(); })
      }
    }.width('100%').height('100%').padding(16)
  }
}
