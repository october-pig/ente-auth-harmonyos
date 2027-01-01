import { assert, assertEquals, describe, it } from '../framework.mjs';
import { Preferences } from '../gen/entry/src/main/ets/storage/Preferences.ts';
import { PreferenceService } from '../gen/entry/src/main/ets/services/PreferenceService.ts';
import { __resetPreferences } from '../shims/kit-arkdata.mjs';

async function reset() { __resetPreferences(); await Preferences.init({}); }
const tags = () => import('../gen/entry/src/main/ets/services/TagOrder.ts');

describe('Auth tag ordering and filters', () => {
  it('orders visible tags with the saved prefix and sorts new tags', async () => {
    const { orderTags } = await tags();
    assertEquals(orderTags(['Work','Bank','Mail'], []), ['Bank','Mail','Work']);
    assertEquals(orderTags(['Bank','Work','Mail','Games'], ['Work','Old','Mail']), ['Work','Mail','Bank','Games']);
  });
  it('preserves the slots of hidden tags and prevents duplicate chips', async () => {
    const { mergeTagOrder, orderTags } = await tags();
    assertEquals(mergeTagOrder(['Bank','Hidden','Work'], ['Work','Bank','New']), ['Work','Hidden','Bank','New']);
    assertEquals(orderTags(['Mail','Bank','Bank'], ['Mail','Mail']), ['Mail','Bank']);
  });
  it('distinguishes untagged from a literal tag with the same name', async () => {
    const { matchesTag } = await tags();
    assert(matchesTag([], '', true));
    assert(!matchesTag(['Untagged'], '', true));
    assert(matchesTag(['Untagged'], 'Untagged', false));
    assert(!matchesTag([], 'Untagged', false));
  });
  it('round trips order across a reload and tolerates malformed preferences', async () => {
    await reset();
    await PreferenceService.setTagOrder(['工作','A,B','a"b']);
    await Preferences.init({});
    assertEquals(await PreferenceService.tagOrder(), ['工作','A,B','a"b']);
    for (const corrupt of ['{', 'null', '[1]', '{"a":false}']) {
      await Preferences.setString('tagOrder', corrupt);
      assertEquals(await PreferenceService.tagOrder(), []);
    }
  });
});
describe('Code display and copy preferences', () => {
  it('persists the three independently, defaults off and supports disabling again', async () => {
    await reset();
    const read = async () => [await PreferenceService.shouldShowLargeIcons(),
      await PreferenceService.shouldAutoFocusOnSearchBar(), await PreferenceService.shouldMinimizeOnCopy()];
    assertEquals(await read(), [false,false,false]);
    await PreferenceService.setShouldShowLargeIcons(true);
    assertEquals(await read(), [true,false,false]);
    await PreferenceService.setShouldAutoFocusOnSearchBar(true);
    await PreferenceService.setShouldMinimizeOnCopy(true);
    await Preferences.init({});
    assertEquals(await read(), [true,true,true]);
    await PreferenceService.setShouldMinimizeOnCopy(false);
    assertEquals(await read(), [true,true,false]);
  });
});

describe('Clipboard completion', () => {
  it('only minimizes after a successful code copy when enabled', async () => {
    await reset();
    const { Clipboard } = await import('../gen/entry/src/main/ets/utils/Clipboard.ts');
    const original = Clipboard.copy;
    const events = [];
    const context = { async moveAbilityToBackground() { events.push('background'); } };
    try {
      Clipboard.copy = async () => { await Promise.resolve(); events.push('copied'); };
      await Clipboard.copyCode('synthetic', context);
      await PreferenceService.setShouldMinimizeOnCopy(true);
      await Clipboard.copyCode('synthetic', context);
      Clipboard.copy = async () => { throw new Error('copy failed'); };
      let error;
      try { await Clipboard.copyCode('synthetic', context); } catch (e) { error = e; }
      assertEquals(error?.message, 'copy failed');
      assertEquals(events, ['copied','copied','background']);
    } finally { Clipboard.copy = original; }
  });
});

describe('Code card privacy', () => {
  it('double tap reveals both values temporarily and backgrounding masks them again', async () => {
    const { readFileSync } = await import('node:fs');
    const { stripTypeScriptTypes } = await import('node:module');
    const source = readFileSync(new URL('../../../entry/src/main/ets/components/CodeCard.ets', import.meta.url), 'utf8');
    const methods = ['formatCode', 'onHideCodesChanged', 'refreshMask', 'toggleMask'].map(name => {
      const start = source.indexOf('  private ' + name + '(');
      assert(start !== -1, 'missing ' + name);
      return source.slice(start, source.indexOf('\n  }', start) + 4);
    }).join('\n');
    let expire;
    const Card = new Function('setTimeout', 'clearTimeout', stripTypeScriptTypes('class Card {\n' + methods + '\n}') +
      ';return Card;')(fn => { expire = fn; return 1; }, () => {});
    const card = Object.assign(new Card(), { hideCodes: true, inBackground: false, rawCurrent: '123456', rawNext: '654321' });
    card.onHideCodesChanged();
    assertEquals([card.currentCode, card.nextCode], ['••• •••','••• •••']);
    card.toggleMask();
    assertEquals([card.currentCode, card.nextCode], ['123 456','654 321']);
    expire();
    assertEquals([card.currentCode, card.nextCode], ['••• •••','••• •••']);
    card.toggleMask();
    card.inBackground = true;
    card.onHideCodesChanged();
    assertEquals([card.currentCode, card.nextCode], ['••• •••','••• •••']);
  });
});
