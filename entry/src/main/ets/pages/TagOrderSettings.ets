import { Configuration } from '../account/Configuration';
import { S } from '../app/AppStrings';
import { PreferenceService } from '../services/PreferenceService';
import { mergeTagOrder, visibleTags } from '../services/TagOrder';
import { CodeStore } from '../store/CodeStore';
import { Toast } from '../utils/Toast';
import { Router } from './Router';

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
    Column({ space: 14 }) {
      if (this.failed) {
        Text(S.settingsSortFailed())
      } else if (this.busy && !this.tags.length) {
        LoadingProgress().width(36).height(36)
      } else if (!this.tags.length && !this.saved.length) {
        Text(S.tagOrderEmpty()).fontColor($r('sys.color.ohos_id_color_secondary'))
      } else {
        Text(S.tagOrderInfo()).fontColor($r('sys.color.ohos_id_color_secondary')).fontSize(14)
        Column() {
          ForEach(this.tags, (tag: string) => {
            Row({ space: 8 }) {
              Text(tag).layoutWeight(1).fontSize(16)
              Button(S.moveTagUp()).enabled(this.tags[0] !== tag).onClick(() => { this.move(tag, -1); })
              Button(S.moveTagDown()).enabled(this.tags[this.tags.length - 1] !== tag).onClick(() => { this.move(tag, 1); })
            }.padding(12).width('100%')
          }, (tag: string) => tag)
        }.width('100%').backgroundColor($r('app.color.surface')).borderRadius(20)
        Button(S.save()).width('100%').enabled(this.tags.length > 0).onClick(() => { this.save(false); })
        Button(S.tagOrderReset()).backgroundColor(Color.Transparent).fontColor($r('app.color.accent'))
          .onClick(() => { this.save(true); })
      }
    }.width('100%').enabled(!this.busy)
  }
}
