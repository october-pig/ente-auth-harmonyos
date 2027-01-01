import { Code } from '../models/Code';

/** Saved tags lead. Tags restored from trash recover their previous slots. */
export function orderTags(tags: string[], saved: string[]): string[] {
  const rest = new Set<string>(tags);
  const ordered: string[] = [];
  for (const tag of saved) {
    if (rest.delete(tag)) { ordered.push(tag); }
  }
  return ordered.concat(Array.from(rest).sort((a: string, b: string) => a.localeCompare(b)));
}

export function visibleTags(codes: Code[], saved: string[]): string[] {
  const tags: string[] = [];
  for (const code of codes) {
    if (!code.hasError && !code.isTrashed) {
      for (const tag of code.display.tags) { tags.push(tag); }
    }
  }
  return orderTags(tags, saved);
}

export function mergeTagOrder(saved: string[], shown: string[]): string[] {
  const visible = new Set<string>(shown);
  const ordered = Array.from(visible);
  let next = 0;
  const merged = Array.from(new Set<string>(saved)).map((tag: string) => visible.has(tag) ? ordered[next++] : tag);
  return merged.concat(ordered.slice(next));
}

export function matchesTag(tags: string[], selected: string, untagged: boolean): boolean {
  return untagged ? tags.length === 0 : selected === '' || tags.includes(selected);
}
