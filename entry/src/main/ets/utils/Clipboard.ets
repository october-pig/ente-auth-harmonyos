/**
 * Clipboard + share utilities (native platform adapters).
 */
import { pasteboard } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { PreferenceService } from '../services/PreferenceService';

export class Clipboard {
  static async copyCode(text: string, context: common.UIAbilityContext): Promise<void> {
    await Clipboard.copy(text);
    try {
      if (await PreferenceService.shouldMinimizeOnCopy()) { await context.moveAbilityToBackground(); }
    } catch (_error) { /* The copy succeeded even if this window cannot minimize. */ }
  }

  static async copy(text: string): Promise<void> {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    await pasteboard.getSystemPasteboard().setData(data);
  }
}

export function isValidEmail(email: string): boolean {
  const re = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  return re.test(email);
}