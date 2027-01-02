import { Configuration } from '../account/Configuration';
import { S } from '../app/AppStrings';
import { PreferenceService } from '../services/PreferenceService';
import { mergeTagOrder, visibleTags } from '../services/TagOrder';
import { CodeStore } from '../store/CodeStore';
import { Toast } from '../utils/Toast';
import { Router } from './Router';
import {
  BusyButton,
  EmptyStateView,
  GhostActionButton,
  IconAction,
  InsetDivider,
} from '../components/NativeControls';
import { Radius, Space, TypeScale } from '../theme/DesignTokens';

@Component
export struct TagOrderSettings {
  @State tags: string[] = [];
  @State busy: boolean = true;
  @State failed: boolean = false;
  private saved: string[] = [];
  private revision: number = Configuration.instance.getAccountRevision();

  aboutToAppear(): void { this.load(); }

  private async load(): Promise<void> {
    try {
      this.saved = await PreferenceService.tagOrder();
      const codes = await CodeStore.instance.getAllCodes(undefined, false);
      Configuration.instance.assertAccountWork(this.revision);
      this.tags = visibleTags(codes, this.saved);
    } catch (_error) { this.failed = true; }
    finally { this.busy = false; }
  }

  private move(tag: string, delta: number): void {
    const i = this.tags.indexOf(tag);
    const to = i + delta;
    if (this.busy || i < 0 || to < 0 || to >= this.tags.length) { return; }
    const next = this.tags.slice();
    next[i] = next[to];
    next[to] = tag;
    this.tags = next;
  }

  private async save(reset: boolean): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    const cfg = Configuration.instance;
    try {
      await cfg.withAccountStorage(this.revision, async () => {
        cfg.assertAccountWork(this.revision);
        await PreferenceService.setTagOrder(reset ? [] : mergeTagOrder(this.saved, this.tags));
      });
      if (Router.currentName() === 'settings-tags') { Router.back(); }
    } catch (_error) { Toast.show(S.settingsSaveFailed()); }
    finally { this.busy = false; }
  }

  build() {
    Column({ space: Space.md }) {
      if (this.failed) {
        EmptyStateView({
          symbol: $r('sys.symbol.exclamationmark_triangle'),
          title: S.settingsSortFailed(),
        })
      } else if (this.busy && !this.tags.length) {
        Row() {
          LoadingProgress().width(36).height(36).color($r('app.color.accent'))
        }.width('100%').height(180).justifyContent(FlexAlign.Center)
      } else if (!this.tags.length && !this.saved.length) {
        EmptyStateView({
          symbol: $r('sys.symbol.label'),
          title: S.tagOrder(),
          message: S.tagOrderEmpty(),
        })
      } else {
        Text(S.tagOrderInfo())
          .fontSize(14)
          .lineHeight(20)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: 4, right: 4 })

        Column() {
          ForEach(this.tags, (tag: string, idx: number) => {
            Column() {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.label'))
                  .fontSize(17)
                  .fontColor([$r('app.color.text_secondary')])
                Text(tag)
                  .layoutWeight(1)
                  .fontSize(TypeScale.body)
                  .fontColor($r('app.color.text_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ left: 6 })
                IconAction({
                  symbol: $r('sys.symbol.chevron_up'),
                  label: S.moveTagUp(),
                  actionEnabled: idx > 0 && !this.busy,
                  onAction: () => { this.move(tag, -1); },
                })
                IconAction({
                  symbol: $r('sys.symbol.chevron_down'),
                  label: S.moveTagDown(),
                  actionEnabled: idx < this.tags.length - 1 && !this.busy,
                  onAction: () => { this.move(tag, 1); },
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .padding({ left: Space.md, right: Space.xs, top: 8, bottom: 8 })

              if (idx < this.tags.length - 1) {
                InsetDivider({ insetStart: Space.md, insetEnd: Space.md })
              }
            }
          }, (tag: string) => tag)
        }
        .width('100%')
        .backgroundColor($r('app.color.surface'))
        .borderRadius(Radius.group)
        .clip(true)

        BusyButton({
          label: S.save(),
          busy: this.busy,
          buttonEnabled: this.tags.length > 0,
          onAction: () => { this.save(false); },
        })
        GhostActionButton({
          label: S.tagOrderReset(),
          buttonEnabled: !this.busy,
          onAction: () => { this.save(true); },
        })
      }
    }
    .width('100%')
    .enabled(!this.busy)
  }
}
