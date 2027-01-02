import { resourceManager } from '@kit.LocalizationKit';
import { util } from '@kit.ArkTS';
import { Toast } from '../utils/Toast';
import { WebsiteIcons } from '../services/WebsiteIcons';
import { websiteHost } from '../models/Websites';
import { S } from '../app/AppStrings';
import { InsetDivider } from './NativeControls';
import { issuerMonogram, Radius, Space, TypeScale } from '../theme/DesignTokens';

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
  private static decoder = new util.TextDecoder();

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

  private static rawSvgText(brand: Brand): string {
    if (!BrandCatalog.svg) { return ''; }
    return BrandCatalog.decoder.decodeToString(BrandCatalog.svg.subarray(brand.offset, brand.offset + brand.length));
  }

  static find(issuer: string, source: string, id: string): Brand | undefined {
    const key = BrandCatalog.id(id || issuer);
    if (id && source) {
      const direct = BrandCatalog.lookup.get(source + '/' + key);
      if (direct !== undefined && source === 'customIcon' && BrandCatalog.usesUnsupportedGradientRef(direct)) {
        return BrandCatalog.lookup.get('simpleIcon/' + key) ?? direct;
      }
      return direct;
    }
    const custom = BrandCatalog.lookup.get('customIcon/' + key);
    const simple = BrandCatalog.lookup.get('simpleIcon/' + key);
    if (custom !== undefined) {
      if (simple !== undefined && BrandCatalog.usesUnsupportedGradientRef(custom)) {
        return simple;
      }
      return custom;
    }
    return simple;
  }

  /** ArkUI's lightweight SVG renderer drops `xlink:href` gradient chains (e.g. Google customIcon). */
  static usesUnsupportedGradientRef(brand: Brand): boolean {
    if (brand.source !== 'customIcon') { return false; }
    return BrandCatalog.rawSvgText(brand).includes('xlink:href');
  }

  /** True when an SVG has no explicit multi-color fills and should be tinted via `fillColor`. */
  static isSingleColorSvg(brand: Brand): boolean {
    if (brand.source === 'simpleIcon') { return true; }
    const hex = brand.color.trim();
    if (/^[0-9A-Fa-f]{6}$/.test(hex)) {
      const raw = BrandCatalog.rawSvgText(brand);
      return !raw.includes('fill=');
    }
    return false;
  }

  /** True when a brand's hex color is near-black and needs theme-adaptive ink in dark mode. */
  static isDarkHexColor(hex: string): boolean {
    const clean = hex.trim().replace(/^#/, '');
    if (!/^[0-9A-Fa-f]{6}$/.test(clean)) { return true; }
    const r = parseInt(clean.substring(0, 2), 16);
    const g = parseInt(clean.substring(2, 4), 16);
    const b = parseInt(clean.substring(4, 6), 16);
    const luminance = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
    return luminance < 0.22;
  }

  static tintColor(brand: Brand): ResourceColor | undefined {
    if (!BrandCatalog.isSingleColorSvg(brand)) { return undefined; }
    if (BrandCatalog.isDarkHexColor(brand.color)) {
      return $r('app.color.text_primary');
    }
    const clean = brand.color.trim().replace(/^#/, '');
    return `#${clean}`;
  }

  static image(brand: Brand): string {
    if (!BrandCatalog.svg) { return ''; }
    return 'data:image/svg+xml;base64,' +
      BrandCatalog.encoder.encodeToStringSync(BrandCatalog.svg.subarray(brand.offset, brand.offset + brand.length));
  }
}

/**
 * Framed brand emblem with guaranteed alignment across all rows:
 *  - renders opt-in website icon or matched SimpleIcon/custom SVG inside a
 *    subtle theme-harmonized squircle tile;
 *  - tints monochrome/dark simpleIcons with adaptive primary ink so GitHub/Apple/
 *    Steam remain crisp in OLED dark mode without bright white sticker boxes;
 *  - falls back to a crisp tinted initial monogram for unbranded entries.
 */
@Component
export struct BrandBadge {
  @Prop large: boolean = false;
  @Prop issuer: string = '';
  @Prop account: string = '';
  @Prop @Watch('refreshRemote') source: string = '';
  @Prop @Watch('refreshRemote') brandId: string = '';
  @Prop trailingSpace: number = 12;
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

  private tileSize(): number {
    return this.large ? 46 : 38;
  }

  private iconSize(): number {
    return this.large ? 26 : 21;
  }

  private tileRadius(): number {
    return this.large ? 13 : 11;
  }

  build() {
    if (this.remote && this.iconsAllowed) {
      Stack() {
        Image(this.remote)
          .width(this.iconSize())
          .height(this.iconSize())
          .objectFit(ImageFit.Contain)
          .borderRadius(4)
          .accessibilityText(this.issuer)
          .onError(() => { this.remote = ''; })
      }
      .width(this.tileSize())
      .height(this.tileSize())
      .borderRadius(this.tileRadius())
      .backgroundColor($r('app.color.icon_tile_bg'))
      .margin({ right: this.trailingSpace })
    } else if (this.brand() !== undefined) {
      Stack() {
        if (BrandCatalog.tintColor(this.brand() as Brand) !== undefined) {
          Image(BrandCatalog.image(this.brand() as Brand))
            .width(this.iconSize())
            .height(this.iconSize())
            .objectFit(ImageFit.Contain)
            .fillColor(BrandCatalog.tintColor(this.brand() as Brand) as ResourceColor)
            .accessibilityText(this.issuer)
        } else {
          Image(BrandCatalog.image(this.brand() as Brand))
            .width(this.iconSize())
            .height(this.iconSize())
            .objectFit(ImageFit.Contain)
            .accessibilityText(this.issuer)
        }
      }
      .width(this.tileSize())
      .height(this.tileSize())
      .borderRadius(this.tileRadius())
      .backgroundColor($r('app.color.icon_tile_bg'))
      .margin({ right: this.trailingSpace })
    } else {
      Stack() {
        Text(issuerMonogram(this.issuer, this.account))
          .fontSize(this.large ? 19 : 16)
          .fontWeight(600)
          .fontColor($r('app.color.accent'))
      }
      .width(this.tileSize())
      .height(this.tileSize())
      .borderRadius(this.tileRadius())
      .backgroundColor($r('app.color.accent_surface'))
      .margin({ right: this.trailingSpace })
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
    Column({ space: Space.sm }) {
      Search({ placeholder: this.iconsAllowed ? S.websiteHint() : S.search(), value: this.query })
        .height(42)
        .backgroundColor($r('app.color.surface_secondary'))
        .onChange((v: string) => {
          this.query = v; this.page = 0; this.request++; this.preview = ''; this.host = ''; this.fetching = false;
        })

      if (this.iconsAllowed && websiteHost(this.query)) {
        Row({ space: Space.sm }) {
          if (this.preview) {
            Stack() {
              Image(this.preview).width(24).height(24).objectFit(ImageFit.Contain)
            }
            .width(38)
            .height(38)
            .borderRadius(Radius.sm)
            .backgroundColor($r('app.color.icon_tile_bg'))
          }
          Text(websiteHost(this.query))
            .fontSize(TypeScale.subhead)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.preview) {
            Button(S.websiteUse(), { type: ButtonType.Normal })
              .height(36)
              .padding({ left: 14, right: 14 })
              .borderRadius(Radius.sm)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .backgroundColor($r('app.color.accent_fill'))
              .fontColor($r('app.color.on_accent'))
              .onClick(() => { this.onChoose('website', this.host); })
          } else {
            Button(S.websiteFetch(), { type: ButtonType.Normal })
              .height(36)
              .padding({ left: 14, right: 14 })
              .borderRadius(Radius.sm)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .backgroundColor($r('app.color.accent_surface'))
              .fontColor($r('app.color.accent'))
              .enabled(!this.fetching)
              .onClick(() => { this.lookup(); })
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Radius.button)
        .backgroundColor($r('app.color.surface'))
      } else if (!this.iconsAllowed && websiteHost(this.query)) {
        Text(S.websiteDisabled())
          .fontSize(TypeScale.caption)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: 4, right: 4 })
      }

      List() {
        ListItem() {
          Column() {
            Row({ space: Space.sm }) {
              Stack() {
                SymbolGlyph($r('sys.symbol.wand_and_stars'))
                  .fontSize(18)
                  .fontColor([$r('app.color.accent')])
              }
              .width(36)
              .height(36)
              .borderRadius(Radius.sm)
              .backgroundColor($r('app.color.accent_surface'))

              Text(S.automaticBrand())
                .fontSize(TypeScale.body)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.accent'))
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .onClick(() => { this.onChoose('', ''); })
            InsetDivider({ insetStart: 62, insetEnd: 14 })
          }
        }

        ForEach(this.matches().slice(this.page * 40, (this.page + 1) * 40), (brand: Brand) => {
          ListItem() {
            Column() {
              Row({ space: Space.sm }) {
                Stack() {
                  if (BrandCatalog.tintColor(brand) !== undefined) {
                    Image(BrandCatalog.image(brand))
                      .width(21)
                      .height(21)
                      .objectFit(ImageFit.Contain)
                      .fillColor(BrandCatalog.tintColor(brand) as ResourceColor)
                  } else {
                    Image(BrandCatalog.image(brand))
                      .width(21)
                      .height(21)
                      .objectFit(ImageFit.Contain)
                  }
                }
                .width(36)
                .height(36)
                .borderRadius(Radius.sm)
                .backgroundColor($r('app.color.icon_tile_bg'))

                Text(brand.title)
                  .fontSize(TypeScale.body)
                  .fontColor($r('app.color.text_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .onClick(() => { this.onChoose(brand.source, BrandCatalog.id(brand.title)); })
              InsetDivider({ insetStart: 62, insetEnd: 14 })
            }
          }
        }, (b: Brand) => b.source + b.title)
      }
      .layoutWeight(1)
      .width('100%')
      .borderRadius(Radius.group)
      .backgroundColor($r('app.color.surface'))
      .clip(true)
      .scrollBar(BarState.Off)

      Row({ space: Space.xs }) {
        Button(S.previousBrands(), { type: ButtonType.Normal })
          .height(42)
          .layoutWeight(1)
          .borderRadius(Radius.control)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.surface_secondary'))
          .fontColor($r('app.color.text_primary'))
          .opacity(this.page > 0 ? 1 : 0.4)
          .enabled(this.page > 0)
          .onClick(() => { this.page--; })

        Button(S.moreBrands(), { type: ButtonType.Normal })
          .height(42)
          .layoutWeight(1)
          .borderRadius(Radius.control)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.surface_secondary'))
          .fontColor($r('app.color.text_primary'))
          .opacity(this.matches().length > (this.page + 1) * 40 ? 1 : 0.4)
          .enabled(this.matches().length > (this.page + 1) * 40)
          .onClick(() => { this.page++; })

        Button(S.cancel(), { type: ButtonType.Normal })
          .height(42)
          .padding({ left: 18, right: 18 })
          .borderRadius(Radius.control)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .backgroundColor(Color.Transparent)
          .fontColor($r('app.color.text_secondary'))
          .onClick(() => { this.onClose(); })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.md })
  }
}
