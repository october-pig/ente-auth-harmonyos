/**
 * HomePage — ArkUI mirror of upstream `ui/home_page.dart`:
 * grouped native code list with integrated search, tag/trash filters,
 * pinned section separation, multi-select action dock, add/sort sheets,
 * and Settings navigation.
 */
import { common } from '@kit.AbilityKit';
import { matchesTag, orderTags, visibleTags } from '../services/TagOrder';
import { promptAction } from '@kit.ArkUI';
import { Code } from '../models/Code';
import { CodeStore, AddResult, compareAsciiLowerCaseNatural } from '../store/CodeStore';
import { AuthenticatorService } from '../services/AuthenticatorService';
import { PreferenceService, CodeSortKey } from '../services/PreferenceService';
import { EventBus, Events } from '../events/EventBus';
import { Configuration } from '../account/Configuration';
import { S } from '../app/AppStrings';
import { CodeCard } from '../components/CodeCard';
import {
  BusyButton,
  CalloutBanner,
  EmptyStateView,
  GhostActionButton,
  InsetDivider,
  SecondaryButton,
  SectionHeader,
} from '../components/NativeControls';
import {
  ScannerLauncher, ImportLauncher, ReorderLauncher, QrLauncher,
  TagInputLauncher, EditEntryLauncher, Router,
} from './Router';
import { CodesParam } from './PageParams';
import { AppLock } from '../services/AppLock';
import { promptPassword } from '../utils/Prompts';
import { Clipboard } from '../utils/Clipboard';
import { getOTP } from '../otp/TotpUtil';
import { OtpTypeUtil } from '../otp/OtpTypes';
import { Toast } from '../utils/Toast';
import { LayoutMetrics, Motion, Radius, Space, TypeScale } from '../theme/DesignTokens';

enum SheetKind {
  none = 0,
  add = 1,
  sort = 3,
}

export const HOME_TITLE_HEIGHT: number = 56;
export const HOME_TITLE_FADE_HEIGHT: number = 8;

@Component
export struct HomePage {
  @State allCodes: Code[] = [];
  @State filteredCodes: Code[] = [];
  @State tags: string[] = [];
  @State selectedTag: string = '';
  @State untagged: boolean = false;
  @State largeIcons: boolean = false;
  private initialFocusRequested: boolean = false;
  @State isTrashOpen: boolean = false;
  @State searchText: string = '';
  private searchController: SearchController = new SearchController();
  @StorageProp('uiStatusTopPx') statusTopPx: number = 0;
  @Prop @Watch('onSortRequested') sortRequest: number = 0;
  @StorageProp('uiNavigationBottomPx') navigationBottomPx: number = 0;
  scroller: Scroller = new Scroller();
  @State sortKey: CodeSortKey = CodeSortKey.issuerName;
  @State isSelectionMode: boolean = false;
  @State selectedKeys: string[] = [];
  @State loaded: boolean = false;
  @State loadError: boolean = false;
  @State migrationStatus: string = '';
  @State migrationRunning: boolean = false;
  private migrationInFlight: boolean = false;
  private static generation: number = 0;
  private generation: number = 0;
  private active: boolean = false;
  private loadRequest: number = 0;
  @State hideCodes: boolean = true;
  @State accountConfigured: boolean = false;
  @State sheetVisible: boolean = false;
  @State sheetKind: number = SheetKind.none;
  @State pendingRoute: string = '';

  private sortEntries: SortEntry[] = [
    new SortEntry(S.codeIssuerHint(), CodeSortKey.issuerName),
    new SortEntry(S.account(), CodeSortKey.accountName),
    new SortEntry(S.mostFrequentlyUsed(), CodeSortKey.mostFrequentlyUsed),
    new SortEntry(S.mostRecentlyUsed(), CodeSortKey.recentlyUsed),
    new SortEntry(S.newestFirst(), CodeSortKey.newestFirst),
    new SortEntry(S.manualSort(), CodeSortKey.manual),
  ];

  aboutToAppear(): void {
    this.active = true;
    this.migrationInFlight = false;
    this.migrationRunning = CodeStore.instance.isOfflineMigrationRunning();
    EventBus.on<object>(Events.OFFLINE_MIGRATION_CHANGED, this.onMigrationChanged);
    this.accountConfigured = Configuration.instance.hasConfiguredAccount();
    HomePage.generation++;
    this.generation = HomePage.generation;
    const appearance: number = this.generation;
    EventBus.on<object>(Events.CODES_UPDATED, this.onCodesUpdated);
    EventBus.on<string[]>(Events.TAG_ORDER_CHANGED, this.onTagOrder);
    EventBus.on<object>(Events.ICONS_CHANGED, this.onIconSize);
    this.onIconSize();
    PreferenceService.codeSortKey().then((k: CodeSortKey) => {
      if (!this.isCurrentAppearance(appearance)) {
        return;
      }
      this.sortKey = k;
      this.applyFiltering();
    });
    PreferenceService.shouldHideCodes().then((v: boolean) => {
      if (!this.isCurrentAppearance(appearance)) {
        return;
      }
      this.hideCodes = v;
    });
    EventBus.on<object>(Events.HIDE_CODES_CHANGED, this.onHideCodesChanged);
    this.loadCodes();
    if (this.accountConfigured) {
      this.migrateOfflineCodes();
    }
  }

  private async migrateOfflineCodes(): Promise<void> {
    if (this.migrationInFlight) {
      return;
    }
    const appearance = this.generation;
    this.migrationInFlight = true;
    this.migrationRunning = CodeStore.instance.isOfflineMigrationRunning();
    this.migrationStatus = '';
    const result = await CodeStore.instance.importOfflineCodes();
    if (!this.isCurrentAppearance(appearance)) {
      return;
    }
    this.migrationInFlight = false;
    this.migrationRunning = false;
    this.migrationStatus = result === 'complete' || result === 'cancelled' ? '' : result;
    this.loadCodes();
  }

  aboutToDisappear(): void {
    this.active = false;
    this.loadRequest++;
    EventBus.off<object>(Events.CODES_UPDATED, this.onCodesUpdated);
    EventBus.off<string[]>(Events.TAG_ORDER_CHANGED, this.onTagOrder);
    EventBus.off<object>(Events.ICONS_CHANGED, this.onIconSize);
    EventBus.off<object>(Events.HIDE_CODES_CHANGED, this.onHideCodesChanged);
    EventBus.off<object>(Events.OFFLINE_MIGRATION_CHANGED, this.onMigrationChanged);
  }

  private onMigrationChanged: (payload: object) => void = () => {
    if (!this.isCurrentAppearance(this.generation)) { return; }
    this.migrationRunning = CodeStore.instance.isOfflineMigrationRunning();
  };

  private onTagOrder: (order: string[]) => void = (order: string[]) => {
    this.tags = orderTags(this.tags, order);
  };

  private onIconSize: () => void = () => {
    const appearance = this.generation;
    PreferenceService.shouldShowLargeIcons().then((large: boolean) => {
      if (this.isCurrentAppearance(appearance)) { this.largeIcons = large; }
    }).catch(() => {});
  };

  private async focusInitialSearch(): Promise<void> {
    if (this.initialFocusRequested) { return; }
    this.initialFocusRequested = true;
    const appearance = this.generation;
    try {
      if (await PreferenceService.shouldAutoFocusOnSearchBar() && this.isCurrentAppearance(appearance) &&
        !Router.currentName()) {
        this.getUIContext().getFocusController().requestFocus('home-code-search');
      }
    } catch (_error) { /* The search field remains available by touch. */ }
  }

  private onCodesUpdated: (payload: object) => void = () => {
    if (this.generation !== HomePage.generation) {
      return;
    }
    this.loadCodes();
  };

  private onHideCodesChanged: (payload: object) => void = () => {
    if (this.generation !== HomePage.generation) {
      return;
    }
    const appearance: number = this.generation;
    PreferenceService.shouldHideCodes().then((v: boolean) => {
      if (this.isCurrentAppearance(appearance)) {
        this.hideCodes = v;
      }
    });
  };

  private isCurrentAppearance(appearance: number): boolean {
    return this.active && appearance === this.generation && appearance === HomePage.generation;
  }

  async loadCodes(): Promise<void> {
    const appearance: number = this.generation;
    const request: number = ++this.loadRequest;
    let codes: Code[];
    let restoredTag = this.selectedTag;
    let order: string[] = [];
    try {
      if (!this.loaded) { restoredTag = await PreferenceService.lastSelectedTag(); }
      codes = await CodeStore.instance.getAllCodes();
      order = await PreferenceService.tagOrder().catch((): string[] => []);
    } catch (e) {
      if (this.isCurrentAppearance(appearance) && request === this.loadRequest) {
        this.allCodes = [];
        this.filteredCodes = [];
        this.tags = [];
        this.selectedKeys = [];
        this.isSelectionMode = false;
        this.loadError = true;
        this.loaded = true;
      }
      return;
    }
    if (!this.isCurrentAppearance(appearance) || request !== this.loadRequest) {
      return;
    }
    this.loadError = false;
    this.allCodes = codes;
    this.reconcileTrashFilter();
    const tagSet = visibleTags(codes, order);
    if (tagSet.length === 0) { this.untagged = false; }
    this.tags = tagSet;
    if (!this.loaded) { this.selectedTag = restoredTag; }
    if (!tagSet.includes(this.selectedTag)) {
      this.selectedTag = '';
    }
    this.loaded = true;
    this.applyFiltering();
  }

  /** Upstream search ranking: issuer matches first, then account, then note/websites. */
  applyFiltering(): void {
    const all: Code[] = this.allCodes;
    let result: Code[] = [];
    if (this.searchText.length > 0) {
      const val: string = this.searchText.toLowerCase();
      const issuerMatch: Code[] = [];
      const accountMatch: Code[] = [];
      const noteMatch: Code[] = [];
      for (let i = 0; i < all.length; i++) {
        const c = all[i];
        if (c.hasError || c.isTrashed !== this.isTrashOpen) {
          continue;
        }
        if (!matchesTag(c.display.tags, this.selectedTag, this.untagged)) {
          continue;
        }
        if (c.issuer.toLowerCase().includes(val)) {
          issuerMatch.push(c);
        } else if (c.account.toLowerCase().includes(val)) {
          accountMatch.push(c);
        } else if (c.note.toLowerCase().includes(val) ||
          c.display.websites?.some((site: string) => site.includes(val.trim()))) {
          noteMatch.push(c);
        }
      }
      result = issuerMatch.concat(accountMatch).concat(noteMatch);
    } else if (this.isTrashOpen) {
      for (let i = 0; i < all.length; i++) {
        const c = all[i];
        if (!c.hasError && c.isTrashed) {
          result.push(c);
        }
      }
    } else {
      for (let i = 0; i < all.length; i++) {
        const c = all[i];
        if (c.hasError || c.isTrashed) {
          continue;
        }
        if (matchesTag(c.display.tags, this.selectedTag, this.untagged)) {
          result.push(c);
        }
      }
    }
    this.filteredCodes = this.sortCodes(result);
  }

  sortCodes(codes: Code[]): Code[] {
    const list: Code[] = codes.slice();
    const key = this.sortKey;
    list.sort((a: Code, b: Code) => {
      if (key === CodeSortKey.accountName) {
        return compareAsciiLowerCaseNatural(a.account, b.account);
      } else if (key === CodeSortKey.mostFrequentlyUsed) {
        return b.display.tapCount - a.display.tapCount;
      } else if (key === CodeSortKey.recentlyUsed) {
        return b.display.lastUsedAt - a.display.lastUsedAt;
      } else if (key === CodeSortKey.newestFirst) {
        return b.createdAt - a.createdAt || (b.generatedID ?? 0) - (a.generatedID ?? 0);
      } else if (key === CodeSortKey.manual) {
        return a.display.position - b.display.position;
      }
      return compareAsciiLowerCaseNatural(a.issuer, b.issuer);
    });
    if (key !== CodeSortKey.manual) {
      const pinned: Code[] = [];
      const rest: Code[] = [];
      for (let i = 0; i < list.length; i++) {
        if (list[i].isPinned) {
          pinned.push(list[i]);
        } else {
          rest.push(list[i]);
        }
      }
      return pinned.concat(rest);
    }
    return list;
  }

  private pinnedSectionCodes(): Code[] {
    if (this.isTrashOpen || this.sortKey === CodeSortKey.manual) {
      return [];
    }
    return this.filteredCodes.filter((c: Code) => c.isPinned);
  }

  private regularSectionCodes(): Code[] {
    if (this.isTrashOpen || this.sortKey === CodeSortKey.manual) {
      return this.filteredCodes;
    }
    return this.filteredCodes.filter((c: Code) => !c.isPinned);
  }

  private hasPinnedSplit(): boolean {
    const pinnedCount: number = this.pinnedSectionCodes().length;
    return pinnedCount > 0 && pinnedCount < this.filteredCodes.length;
  }

  hasErrorCodes(): boolean {
    for (let i = 0; i < this.allCodes.length; i++) {
      if (this.allCodes[i].hasError) {
        return true;
      }
    }
    return false;
  }

  noCodesAnywhere(): boolean {
    return this.allCodes.length === 0 && !this.loadError;
  }

  hasTrashedCodes(): boolean {
    for (let i = 0; i < this.allCodes.length; i++) {
      if (!this.allCodes[i].hasError && this.allCodes[i].isTrashed) {
        return true;
      }
    }
    return false;
  }

  toggleSelection(key: string): void {
    const idx = this.selectedKeys.indexOf(key);
    if (idx >= 0) {
      this.selectedKeys = this.selectedKeys.filter((k: string) => k !== key);
    } else {
      const next = this.selectedKeys.slice();
      next.push(key);
      this.selectedKeys = next;
    }
    this.isSelectionMode = this.selectedKeys.length > 0;
  }

  clearSelection(): void {
    this.selectedKeys = [];
    this.isSelectionMode = false;
  }

  codesForKeys(): Code[] {
    const out: Code[] = [];
    for (let i = 0; i < this.allCodes.length; i++) {
      if (this.selectedKeys.includes(this.allCodes[i].selectionKey)) {
        out.push(this.allCodes[i]);
      }
    }
    return out;
  }

  async onPinSelected(): Promise<void> {
    const codes = this.codesForKeys();
    let changed = false;
    for (let i = 0; i < codes.length; i++) {
      const c = codes[i];
      const updated = c.copyWith(undefined, undefined, undefined, undefined, undefined,
        undefined, undefined, undefined, c.display.copyWith(!c.isPinned));
      const res = await CodeStore.instance.addCode(updated, false);
      if (res !== AddResult.duplicate) {
        changed = true;
      }
    }
    this.clearSelection();
    if (changed) {
      await AuthenticatorService.instance.onlineSync();
      Toast.show(codes.length === 1
        ? S.pinnedCodeMessage(codes[0].issuerAccount)
        : S.pinnedCount(codes.length));
    }
  }

  async onTrashSelected(): Promise<void> {
    const codes = this.codesForKeys();
    const ok = await ConfirmDialog.show(
      S.trashCode(),
      codes.length === 1 ? S.trashCodeMessage(codes[0].issuerAccount)
        : S.moveMultipleToTrashMessage(codes.length),
      S.trash());
    if (!ok) {
      return;
    }
    for (let i = 0; i < codes.length; i++) {
      const c = codes[i];
      const updated = c.copyWith(undefined, undefined, undefined, undefined, undefined,
        undefined, undefined, undefined, c.display.copyWith(undefined, true));
      await CodeStore.instance.addCode(updated, false);
    }
    this.clearSelection();
    await AuthenticatorService.instance.onlineSync();
    this.loadCodes();
  }

  async onRestoreSelected(): Promise<void> {
    const codes = this.codesForKeys();
    for (let i = 0; i < codes.length; i++) {
      const c = codes[i];
      const updated = c.copyWith(undefined, undefined, undefined, undefined, undefined,
        undefined, undefined, undefined, c.display.copyWith(undefined, false));
      await CodeStore.instance.addCode(updated, false);
    }
    this.clearSelection();
    await AuthenticatorService.instance.onlineSync();
    this.loadCodes();
  }

  async onDeleteSelected(): Promise<void> {
    const codes = this.codesForKeys();
    const ok = await ConfirmDialog.show(S.deleteCodeTitle(), S.deleteCodeMessage(), S.delete());
    if (!ok) {
      return;
    }
    for (let i = 0; i < codes.length; i++) {
      await CodeStore.instance.removeCode(codes[i]);
    }
    this.clearSelection();
    this.loadCodes();
  }

  private authenticatingAction: boolean = false;

  private async authorizeCodeAction(): Promise<boolean> {
    if (this.authenticatingAction) { return false; }
    this.authenticatingAction = true;
    try { return await AppLock.authorizeAction(() => promptPassword(false)) && this.active; }
    catch (_error) { Toast.show(S.lockFailed()); return false; }
    finally { this.authenticatingAction = false; }
  }

  async onEditCode(code: Code): Promise<void> {
    if (!await this.authorizeCodeAction()) { return; }
    this.clearSelection();
    (new EditEntryLauncher()).launchEntry(code);
  }

  private canShareSelection(): boolean {
    const codes = this.codesForKeys();
    return codes.length > 0 && codes.every((code: Code) => OtpTypeUtil.canShareCodes(code.type));
  }

  private async copySelection(): Promise<void> {
    const codes = this.codesForKeys();
    const values: string[] = [];
    try {
      for (const code of codes) { values.push(await getOTP(code)); }
      if (values.length === 0 || !this.active) { return; }
      await Clipboard.copyCode(values.join('\n'), getContext(this) as common.UIAbilityContext);
      this.clearSelection();
      Toast.show(S.codesCopied());
    } catch (_error) { Toast.show(S.somethingWentWrong()); }
  }

  private async onShareCodes(codes: Code[]): Promise<void> {
    if (!codes.length || !await this.authorizeCodeAction()) { return; }
    this.clearSelection();
    Router.push('share', new CodesParam(codes));
  }

  async onShowQr(code: Code): Promise<void> {
    if (!await this.authorizeCodeAction()) { return; }
    this.clearSelection();
    (new QrLauncher()).launch(code);
  }

  async onAddTag(): Promise<void> {
    const tagName: string = await (new TagInputLauncher()).prompt(this.tags);
    if (tagName === '') {
      return;
    }
    const codes = this.codesForKeys();
    for (let i = 0; i < codes.length; i++) {
      const c = codes[i];
      const updatedTags = c.display.tags.slice();
      if (!updatedTags.includes(tagName)) {
        updatedTags.push(tagName);
      }
      const updated = c.copyWith(undefined, undefined, undefined, undefined, undefined,
        undefined, undefined, undefined, c.display.copyWith(undefined, undefined, undefined,
          undefined, updatedTags));
      await CodeStore.instance.addCode(updated, false);
    }
    this.clearSelection();
    await AuthenticatorService.instance.onlineSync();
    this.loadCodes();
  }

  updateMetadataAfterCopy(code: Code): void {
    const key = this.sortKey;
    if (key !== CodeSortKey.mostFrequentlyUsed && key !== CodeSortKey.recentlyUsed) {
      return;
    }
    setTimeout(async () => {
      const updated = code.copyWith(undefined, undefined, undefined, undefined, undefined,
        undefined, undefined, undefined,
        code.display.copyWith(undefined, undefined, Date.now() * 1000, code.display.tapCount + 1));
      await CodeStore.instance.addCode(updated, false);
    }, 100);
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        this.buildListArea()
        this.buildSelectionBar()
      }
      .width('100%')
      .height('100%')

      // Floating primary add button
      if (this.loaded && this.allCodes.length > 0 && !this.isSelectionMode) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(24)
            .fontColor([$r('app.color.on_accent')])
        }
        .width(54)
        .height(54)
        .borderRadius(27)
        .clip(true)
        .accessibilityText(S.addCode())
        .backgroundColor($r('app.color.accent_fill'))
        .shadow({ radius: 18, color: '#2E000000', offsetX: 0, offsetY: 6 })
        .margin({ right: 20, bottom: 20 + this.bottomInset() })
        .onClick(() => {
          this.openSheet(SheetKind.add);
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .bindSheet($$this.sheetVisible, this.buildActiveSheet(), {
      height: this.sheetKind === SheetKind.add ? 290 : 410,
      showClose: true,
      backgroundColor: $r('app.color.page'),
      title: { title: this.sheetTitle() },
      onDisappear: () => {
        this.sheetVisible = false;
        this.sheetKind = SheetKind.none;
        const route: string = this.pendingRoute;
        this.pendingRoute = '';
        if (route.length > 0) {
          Router.push(route, undefined);
        }
      },
    })
  }

  private openSheet(kind: number): void {
    this.sheetKind = kind;
    this.sheetVisible = true;
  }

  private closeSheet(): void {
    this.sheetVisible = false;
  }

  private navigateFromSheet(route: string): void {
    this.pendingRoute = route;
    this.closeSheet();
  }

  private sheetTitle(): string {
    if (this.sheetKind === SheetKind.add) {
      return S.addCode();
    }
    return S.editOrder();
  }

  @Builder
  buildActiveSheet() {
    if (this.sheetKind === SheetKind.add) {
      this.buildAddSheet()
    } else if (this.sheetKind === SheetKind.sort) {
      this.buildSortSheet()
    }
  }

  private reconcileTrashFilter(): void {
    if (this.isTrashOpen && !this.hasTrashedCodes()) {
      this.isTrashOpen = false;
      this.clearSelection();
    }
  }

  private topClearance(): number {
    return this.getUIContext().px2vp(this.statusTopPx) + HOME_TITLE_HEIGHT + HOME_TITLE_FADE_HEIGHT;
  }

  private onSortRequested(): void {
    this.openSheet(SheetKind.sort);
  }

  private bottomInset(): number {
    return this.getUIContext().px2vp(this.navigationBottomPx);
  }

  @Builder
  buildSearch() {
    Search({ value: this.searchText, placeholder: S.searchHint(), controller: this.searchController })
      .id('home-code-search')
      .onAppear(() => { this.focusInitialSearch(); })
      .height(42)
      .width('100%')
      .backgroundColor($r('app.color.surface'))
      .placeholderColor($r('app.color.text_tertiary'))
      .textFont({ size: 15 })
      .placeholderFont({ size: 15 })
      .onChange((v: string) => { this.searchText = v; this.applyFiltering(); })
      .onSubmit(() => { this.searchController.stopEditing(); })
  }

  private tagWrite: Promise<void> = Promise.resolve();

  private selectTag(tag: string, trash: boolean, untagged: boolean = false): void {
    this.tagWrite = this.tagWrite.then(async () => {
      await PreferenceService.setLastSelectedTag(tag);
      if (this.active) {
        this.selectedTag = tag;
        this.isTrashOpen = trash;
        this.untagged = untagged;
        this.clearSelection();
        this.applyFiltering();
      }
    }).catch(() => { Toast.show(S.settingsSaveFailed()); });
  }

  @Builder
  buildChips() {
    Scroll() {
      Row({ space: 8 }) {
        if (this.hasTrashedCodes()) {
          ChipItem({
            label: S.all(),
            selected: this.selectedTag === '' && !this.isTrashOpen && !this.untagged,
            onTap: () => {
              this.selectTag('', false);
            },
          })
        }
        if (this.hasTrashedCodes()) {
          ChipItem({
            label: S.trash(),
            selected: this.isTrashOpen,
            onTap: () => {
              this.selectTag('', !this.isTrashOpen);
            },
          })
        }
        if (this.tags.length > 0) {
          ChipItem({
            label: S.untaggedCodes(),
            selected: this.untagged,
            onTap: () => { this.selectTag('', false, !this.untagged); },
          })
        }
        ForEach(this.tags, (tag: string) => {
          ChipItem({
            label: tag,
            selected: this.selectedTag === tag && !this.isTrashOpen,
            onTap: () => {
              this.selectTag(this.selectedTag === tag ? '' : tag, false);
            },
          })
        }, (tag: string) => tag)
      }
      .padding({ top: 2, bottom: 2 })
    }
    .align(Alignment.Start)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .height(38)
    .width('100%')
  }

  @Builder
  buildCodeGroup(codes: Code[]) {
    ListItemGroup() {
      ForEach(codes, (code: Code, idx: number) => {
        ListItem() {
          CodeCard({
            code: code,
            isSelectionMode: this.isSelectionMode,
            isSelected: this.selectedKeys.includes(code.selectionKey),
            hideCodes: this.hideCodes,
            largeIcons: this.largeIcons,
            accountConfigured: this.accountConfigured,
            index: idx,
            isLast: idx === codes.length - 1,
            onLongPressAction: () => {
              this.toggleSelection(code.selectionKey);
            },
            onCopied: () => {
              this.updateMetadataAfterCopy(code);
            },
          })
        }
      }, (code: Code) => `${code.selectionKey}_${this.sortKey}`)
    }
    .width('100%')
    .borderRadius(Radius.group)
    .backgroundColor($r('app.color.surface'))
    .clip(true)
  }

  @Builder
  buildListArea() {
    List({ space: 10, scroller: this.scroller }) {
      ListItem() { this.buildSearch() }

      if (this.hasTrashedCodes() || this.tags.length > 0) {
        ListItem() { this.buildChips() }
      }

      if (this.isTrashOpen) {
        ListItem() {
          CalloutBanner({
            message: S.trashBannerHint(),
            tone: 'warning',
            symbol: $r('sys.symbol.trash'),
          })
        }
      }

      if (!this.loaded) {
        ListItem() {
          Row() {
            LoadingProgress().width(36).height(36).color($r('app.color.accent'))
          }.width('100%').height(220).justifyContent(FlexAlign.Center)
        }
      } else {
        if (this.migrationRunning) {
          ListItem() {
            Row({ space: 10 }) {
              LoadingProgress().width(18).height(18).color($r('app.color.accent'))
              Text(S.offlineMigrationRunning())
                .fontSize(TypeScale.caption)
                .fontColor($r('app.color.text_primary'))
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(Radius.banner)
            .backgroundColor($r('app.color.accent_surface'))
          }
        } else if (this.migrationStatus !== '') {
          ListItem() {
            Column({ space: 10 }) {
              CalloutBanner({
                message: this.migrationStatus === 'unreadable' ? S.offlineMigrationUnreadable() :
                  (this.migrationStatus === 'uncertain' ? S.offlineMigrationUncertain() : S.offlineMigrationPending()),
                tone: 'warning',
                symbol: $r('sys.symbol.exclamationmark_triangle'),
              })
              SecondaryButton({
                label: S.retryReadCodes(),
                elevated: true,
                onAction: () => { this.migrateOfflineCodes(); },
              })
            }
            .width('100%')
          }
        }

        if (this.loadError) {
          ListItem() {
            Column({ space: Space.md }) {
              EmptyStateView({
                symbol: $r('sys.symbol.exclamationmark_triangle'),
                title: S.unableToReadCodes(),
                message: S.storedCodesReadError(),
              })
              BusyButton({
                label: S.retryReadCodes(),
                onAction: () => { this.loadCodes(); },
              })
                .constraintSize({ maxWidth: 260 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ top: Space.lg, bottom: Space.xl })
          }
        } else if (this.filteredCodes.length === 0 && this.searchText === '' && this.noCodesAnywhere()) {
          ListItem() {
            Column({ space: Space.sm }) {
              Image($r('app.media.ente_auth'))
                .width(68)
                .height(68)
                .borderRadius(18)
                .shadow({ radius: 14, color: '#18000000', offsetY: 4 })
                .margin({ bottom: Space.xs })
                .accessibilityText(S.appName())

              Text(S.setupFirstAccount())
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
                .textAlign(TextAlign.Center)

              Text(S.hintForMobile())
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
                .textAlign(TextAlign.Center)
                .margin({ bottom: Space.md })

              Column({ space: 10 }) {
                BusyButton({
                  label: S.scanAQrCode(),
                  onAction: () => { ScannerLauncher.launchScan(); },
                })
                SecondaryButton({
                  label: S.importEnterSetupKey(),
                  elevated: true,
                  onAction: () => { (new EditEntryLauncher()).launchEntry(undefined); },
                })
                GhostActionButton({
                  label: S.importCodes(),
                  onAction: () => { ImportLauncher.launch(); },
                })
              }
              .width('100%')
              .constraintSize({ maxWidth: 300 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ left: Space.lg, right: Space.lg, top: 44, bottom: Space.xxl })
          }
        } else if (this.filteredCodes.length === 0 && !this.hasErrorCodes()) {
          ListItem() {
            EmptyStateView({
              symbol: this.searchText.length > 0 ? $r('sys.symbol.magnifyingglass') : $r('sys.symbol.lock_shield'),
              title: this.searchText.length > 0 ? S.noMatchingCodes() : S.noResult(),
              message: this.searchText.length > 0 ? '' : S.allTabEmptyHint(),
            })
          }
        } else {
          if (this.hasErrorCodes()) {
            ListItem() {
              CalloutBanner({
                message: S.somethingWentWrongParsingCode(this.allCodes.length),
                tone: 'danger',
                symbol: $r('sys.symbol.exclamationmark_triangle'),
              })
            }
          }

          if (this.hasPinnedSplit()) {
            ListItem() {
              SectionHeader({ title: S.pinSectionTitle(), topPadding: 4 })
            }
            this.buildCodeGroup(this.pinnedSectionCodes())

            ListItem() {
              SectionHeader({ title: S.allCodesSectionTitle(), topPadding: 10 })
            }
            this.buildCodeGroup(this.regularSectionCodes())
          } else {
            this.buildCodeGroup(this.filteredCodes)
          }
        }
      }
    }
    .layoutWeight(1)
    .width('100%')
    .constraintSize({ maxWidth: LayoutMetrics.listMaxWidth })
    .scrollBar(BarState.Off)
    .padding({ left: LayoutMetrics.pageGutter, right: LayoutMetrics.pageGutter })
    .contentStartOffset(this.topClearance())
    .contentEndOffset(104 + this.bottomInset())
  }

  @Builder
  buildSelectionBar() {
    if (this.isSelectionMode) {
      Column() {
        Row() {
          Text(S.selectedCount(this.selectedKeys.length))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
          Button(S.cancel(), { type: ButtonType.Normal })
            .height(32)
            .padding({ left: 10, right: 10 })
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.accent'))
            .backgroundColor(Color.Transparent)
            .onClick(() => { this.clearSelection(); })
        }
        .width('100%')
        .padding({ left: Space.md, right: Space.xs, top: 8, bottom: 2 })

        Scroll() {
          Row({ space: 4 }) {
            if (!this.isTrashOpen) {
              SelectionBarAction({
                symbol: $r('sys.symbol.doc_text_on_doc_text'),
                label: S.copyCodes(),
                onTap: () => { this.copySelection(); },
              })
              if (this.selectedKeys.length === 1) {
                SelectionBarAction({
                  symbol: $r('sys.symbol.qrcode'),
                  label: S.qrCode(),
                  onTap: () => {
                    const codes = this.codesForKeys();
                    if (codes.length === 1) { this.onShowQr(codes[0]); }
                  },
                })
              }
              if (this.canShareSelection()) {
                SelectionBarAction({
                  symbol: $r('sys.symbol.share'),
                  label: S.share(),
                  onTap: () => { this.onShareCodes(this.codesForKeys()); },
                })
              }
            }
            SelectionBarAction({
              symbol: $r('sys.symbol.pin'),
              label: S.pinText(),
              onTap: () => { this.onPinSelected(); },
            })
            SelectionBarAction({
              symbol: $r('sys.symbol.label'),
              label: S.addTag(),
              onTap: () => { this.onAddTag(); },
            })
            if (this.selectedKeys.length === 1) {
              SelectionBarAction({
                symbol: $r('sys.symbol.square_and_pencil'),
                label: S.edit(),
                onTap: () => {
                  const codes = this.codesForKeys();
                  if (codes.length === 1) { this.onEditCode(codes[0]); }
                },
              })
            }
            if (this.isTrashOpen) {
              SelectionBarAction({
                symbol: $r('sys.symbol.arrow_counterclockwise'),
                label: S.restore(),
                onTap: () => { this.onRestoreSelected(); },
              })
              SelectionBarAction({
                symbol: $r('sys.symbol.trash'),
                label: S.delete(),
                destructive: true,
                onTap: () => { this.onDeleteSelected(); },
              })
            } else {
              SelectionBarAction({
                symbol: $r('sys.symbol.trash'),
                label: S.trash(),
                destructive: true,
                onTap: () => { this.onTrashSelected(); },
              })
            }
          }
          .padding({ left: Space.sm, right: Space.sm, bottom: 8 })
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .backgroundColor($r('app.color.surface'))
      .border({ width: { top: LayoutMetrics.dividerStroke }, color: $r('app.color.divider') })
      .padding({ bottom: this.bottomInset() })
      .transition(TransitionEffect.move(TransitionEdge.BOTTOM).animation({ duration: Motion.standard, curve: Curve.EaseOut }))
    }
  }

  @Builder
  buildAddSheet() {
    Column() {
      Column() {
        SheetActionRow({
          symbol: $r('sys.symbol.qrcode'),
          label: S.scanAQrCode(),
          accent: true,
          onTap: () => { this.navigateFromSheet('scanner'); },
        })
        InsetDivider({ insetStart: 62, insetEnd: 16 })
        SheetActionRow({
          symbol: $r('sys.symbol.keyboard'),
          label: S.enterDetailsManually(),
          onTap: () => { this.navigateFromSheet('setup'); },
        })
        InsetDivider({ insetStart: 62, insetEnd: 16 })
        SheetActionRow({
          symbol: $r('sys.symbol.download'),
          label: S.importCodes(),
          onTap: () => { this.navigateFromSheet('import'); },
        })
      }
      .width('100%')
      .borderRadius(Radius.group)
      .backgroundColor($r('app.color.surface'))
      .clip(true)
    }
    .width('100%')
    .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.lg })
  }

  @Builder
  buildSortSheet() {
    Column() {
      Column() {
        ForEach(this.sortEntries, (entry: SortEntry, idx: number) => {
          MenuRow({
            label: entry.label,
            checked: this.sortKey === entry.key,
            isLast: idx === this.sortEntries.length - 1,
            onTap: () => {
              this.sortKey = entry.key;
              PreferenceService.setCodeSortKey(entry.key);
              this.closeSheet();
              this.applyFiltering();
              if (entry.key === CodeSortKey.manual) {
                ReorderLauncher.launch(this.allCodes);
              }
            },
          })
        }, (entry: SortEntry) => entry.label)
      }
      .width('100%')
      .borderRadius(Radius.group)
      .backgroundColor($r('app.color.surface'))
      .clip(true)
    }
    .width('100%')
    .padding({ left: Space.md, right: Space.md, top: Space.xs, bottom: Space.lg })
  }
}

@Component
struct ChipItem {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  onTap: () => void = () => {
  };

  build() {
    Button(this.label, { type: ButtonType.Normal })
      .height(32)
      .fontSize(13)
      .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.selected ? $r('app.color.on_accent') : $r('app.color.text_secondary'))
      .padding({ left: 14, right: 14 })
      .backgroundColor(this.selected ? $r('app.color.accent_fill') : $r('app.color.surface'))
      .borderRadius(16)
      .clip(true)
      .animation({ duration: Motion.quick, curve: Curve.EaseOut })
      .onClick(() => {
        this.onTap();
      })
  }
}

class SortEntry {
  label: string = '';
  key: CodeSortKey = CodeSortKey.issuerName;

  constructor(label: string, key: CodeSortKey) {
    this.label = label;
    this.key = key;
  }
}

@Component
struct SelectionBarAction {
  @Prop symbol: Resource = $r('sys.symbol.pin');
  @Prop label: string = '';
  @Prop destructive: boolean = false;
  onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 4 }) {
        SymbolGlyph(this.symbol)
          .fontSize(20)
          .fontColor([this.destructive ? $r('app.color.danger') : $r('app.color.text_primary')])
        Text(this.label)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.destructive ? $r('app.color.danger') : $r('app.color.text_secondary'))
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Center)
      .justifyContent(FlexAlign.Center)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    }
    .constraintSize({ minWidth: 62, minHeight: 54 })
    .borderRadius(Radius.control)
    .backgroundColor(Color.Transparent)
    .accessibilityText(this.label)
    .onClick(() => { this.onTap(); })
  }
}

@Component
struct SheetActionRow {
  @Prop symbol: Resource = $r('sys.symbol.qrcode');
  @Prop label: string = '';
  @Prop accent: boolean = false;
  onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        Stack() {
          SymbolGlyph(this.symbol)
            .fontSize(18)
            .fontColor([this.accent ? $r('app.color.accent') : $r('app.color.text_primary')])
        }
        .width(36)
        .height(36)
        .borderRadius(Radius.sm)
        .backgroundColor(this.accent ? $r('app.color.accent_surface') : $r('app.color.surface_secondary'))

        Text(this.label)
          .fontSize(TypeScale.body)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(15)
          .fontColor([$r('app.color.text_tertiary')])
      }
      .width('100%')
      .padding({ left: 14, right: 16, top: 12, bottom: 12 })
    }
    .width('100%')
    .constraintSize({ minHeight: 60 })
    .backgroundColor(Color.Transparent)
    .onClick(() => { this.onTap(); })
  }
}

@Component
struct MenuRow {
  @Prop label: string = '';
  @Prop checked: boolean = false;
  @Prop isLast: boolean = true;
  onTap: () => void = () => {
  };

  build() {
    Column() {
      Button({ type: ButtonType.Normal }) {
        Row() {
          Text(this.label)
            .fontSize(TypeScale.body)
            .fontWeight(this.checked ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.checked ? $r('app.color.accent') : $r('app.color.text_primary'))
            .layoutWeight(1)
          if (this.checked) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(18)
              .fontColor([$r('app.color.accent')])
          }
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 14, bottom: 14 })
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .backgroundColor(Color.Transparent)
      .onClick(() => {
        this.onTap();
      })
      if (!this.isLast) {
        InsetDivider({ insetStart: 18, insetEnd: 18 })
      }
    }
  }
}

/** Confirm dialog helper (native AlertDialog). */
export class ConfirmDialog {
  static async show(title: string, message: string, confirmLabel: string): Promise<boolean> {
    return new Promise<boolean>((resolve) => {
      promptAction.showDialog({
        title: title,
        message: message,
        buttons: [
          { text: S.cancel(), color: $r('app.color.text_secondary') },
          { text: confirmLabel, color: confirmLabel === S.delete() ? $r('app.color.danger') : $r('app.color.accent') },
        ],
      }).then((result) => {
        resolve(result.index === 1);
      }).catch(() => {
        resolve(false);
      });
    });
  }
}
