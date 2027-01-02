import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { S } from '../app/AppStrings';
import { Configuration } from '../account/Configuration';
import { Code } from '../models/Code';
import { websiteHost } from '../models/Websites';
import { OtpType } from '../otp/OtpTypes';
import { getOTP } from '../otp/TotpUtil';
import { WebsiteIcons } from '../services/WebsiteIcons';
import { CodeStore } from '../store/CodeStore';
import { Clipboard } from '../utils/Clipboard';
import { Toast } from '../utils/Toast';
import { Router } from './Router';
import { EmptyStateView, InsetDivider } from '../components/NativeControls';
import { BrandBadge } from '../components/BrandIcon';
import { Radius, Space, TypeScale } from '../theme/DesignTokens';

@Component
export struct WebsiteSettings {
  @State iconsAllowed: boolean = WebsiteIcons.enabled();
  @State busy: boolean = false;
  @State loading: boolean = true;
  @State failed: boolean = false;
  @State query: string = '';
  @State linked: Code[] = [];
  @StorageProp('appInBackground') @Watch('visibilityChanged') inBackground: boolean = false;
  private epoch: number = 0;
  private revision: number = Configuration.instance.getAccountRevision();

  aboutToAppear(): void { this.loadSites(); }
  aboutToDisappear(): void { this.conceal(); }

  private visibilityChanged(): void {
    if (this.inBackground) { this.conceal(); }
    else { this.loadSites(); }
  }

  private conceal(): void {
    this.epoch++;
    this.linked = [];
    this.query = '';
    this.loading = true;
  }

  private async loadSites(): Promise<void> {
    const epoch = this.epoch;
    try {
      const codes = await CodeStore.instance.getAllCodes();
      if (this.inBackground || epoch !== this.epoch) { return; }
      Configuration.instance.assertAccountWork(this.revision);
      this.failed = false;
      this.linked = codes.filter((c: Code) => !c.hasError && !c.isTrashed &&
        c.type !== OtpType.hotp && c.display.websites.length > 0);
    } catch (_error) { if (epoch === this.epoch) { this.failed = true; } }
    finally { if (epoch === this.epoch) { this.loading = false; } }
  }

  private matches(): Code[] {
    const host = websiteHost(this.query);
    return this.query.trim() ? this.linked.filter((c: Code) => c.display.websites.includes(host)) : this.linked;
  }

  private async change(value: boolean): Promise<void> {
    if (this.busy || this.iconsAllowed === value) { return; }
    this.iconsAllowed = value;
    this.busy = true;
    try {
      if (value) {
        const result = await promptAction.showDialog({
          title: S.websiteIcons(),
          message: S.websiteConsent(),
          buttons: [
            { text: S.cancel(), color: $r('app.color.text_secondary') },
            { text: S.websiteEnable(), color: $r('app.color.accent') },
          ],
        });
        if (result.index !== 1 || this.inBackground || Router.currentName() !== 'settings-websites') { return; }
      }
      const cfg = Configuration.instance;
      await cfg.withAccountStorage(this.revision, async () => {
        cfg.assertAccountWork(this.revision);
        await WebsiteIcons.setEnabled(value);
      });
    } catch (_error) { Toast.show(S.settingsSaveFailed()); }
    finally {
      this.iconsAllowed = WebsiteIcons.enabled();
      AppStorage.setOrCreate<boolean>('websiteIcons', this.iconsAllowed);
      this.busy = false;
    }
  }

  private async copy(entry: Code): Promise<void> {
    if (this.busy || this.inBackground) { return; }
    const epoch = this.epoch;
    this.busy = true;
    try {
      const otp = await getOTP(entry);
      Configuration.instance.assertAccountWork(this.revision);
      if (epoch !== this.epoch || this.inBackground ||
        Router.currentName() !== 'settings-websites' || AppStorage.get<boolean>('appLocked')) {
        return;
      }
      await Clipboard.copyCode(otp, getContext(this) as common.UIAbilityContext);
      Toast.show(S.copiedToClipboard());
    } catch (_error) { Toast.show(S.somethingWentWrong()); }
    finally { this.busy = false; }
  }

  build() {
    Column({ space: Space.md }) {
      // Explicit privacy-consent toggle for website icon downloads
      Column({ space: 10 }) {
        Row({ space: 12 }) {
          Text(S.websiteIcons())
            .layoutWeight(1)
            .fontSize(TypeScale.body)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Toggle({ type: ToggleType.Switch, isOn: this.iconsAllowed })
            .selectedColor($r('app.color.accent_fill'))
            .enabled(!this.busy)
            .accessibilityText(S.websiteIcons())
            .onChange((v: boolean) => { this.change(v); })
        }
        .width('100%')

        Text(S.websiteConsent())
          .fontSize(13)
          .lineHeight(19)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
      .width('100%')
      .padding(Space.md)
      .borderRadius(Radius.group)
      .backgroundColor($r('app.color.surface'))

      Text(S.websiteHelp())
        .fontSize(13)
        .lineHeight(19)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .padding({ left: 4, right: 4 })

      Search({ value: this.query, placeholder: S.websiteHint() })
        .height(42)
        .width('100%')
        .backgroundColor($r('app.color.surface'))
        .placeholderColor($r('app.color.text_tertiary'))
        .onChange((v: string) => { this.query = v; })

      if (this.loading) {
        Row() {
          LoadingProgress().width(36).height(36).color($r('app.color.accent'))
        }.width('100%').height(140).justifyContent(FlexAlign.Center)
      } else if (this.failed) {
        EmptyStateView({
          symbol: $r('sys.symbol.exclamationmark_triangle'),
          title: S.somethingWentWrong(),
        })
      } else if (this.matches().length === 0) {
        EmptyStateView({
          symbol: $r('sys.symbol.link'),
          title: this.linked.length ? S.noResult() : S.websiteNoEntries(),
        })
      } else {
        Column() {
          ForEach(this.matches(), (code: Code, idx: number) => {
            Column() {
              Row({ space: 10 }) {
                BrandBadge({
                  large: false,
                  issuer: code.issuer,
                  account: code.account,
                  source: code.display.iconSrc,
                  brandId: code.display.iconID,
                  trailingSpace: 2,
                })
                Column({ space: 3 }) {
                  Text(code.issuerAccount)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(code.display.websites.join(', '))
                    .fontSize(13)
                    .fontColor($r('app.color.text_secondary'))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button({ type: ButtonType.Normal }) {
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
                      .fontSize(14)
                      .fontColor([$r('app.color.accent')])
                    Text(S.copyCodes())
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.accent'))
                  }
                  .padding({ left: 10, right: 10 })
                }
                .height(34)
                .borderRadius(Radius.sm)
                .backgroundColor($r('app.color.accent_surface'))
                .enabled(!this.busy)
                .onClick(() => { this.copy(code); })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({ left: Space.md, right: Space.md, top: 12, bottom: 12 })

              if (idx < this.matches().length - 1) {
                InsetDivider({ insetStart: 66, insetEnd: Space.md })
              }
            }
          }, (code: Code) => code.selectionKey)
        }
        .width('100%')
        .borderRadius(Radius.group)
        .backgroundColor($r('app.color.surface'))
        .clip(true)
      }
    }
    .width('100%')
  }
}
