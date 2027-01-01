/** Bounded bplist00 and NSKeyedArchiver subset used by OTP Auth exports. */
type Value = Object | null;
type Dictionary = Map<string, Value>;

class UID {
  value: number;
  constructor(value: number) { this.value = value; }
}

class Budget {
  left: number;
  constructor(size: number) { this.left = size * 16; }
  consume(amount: number): void {
    if (amount < 0 || amount > this.left) { throw new Error('Archive expansion limit exceeded'); }
    this.left -= amount;
  }
}

export function archiveMap(value: Value | undefined): Dictionary {
  if (!(value instanceof Map)) { throw new Error('Expected archive dictionary'); }
  return value as Dictionary;
}

export function archiveArray(value: Value | undefined): Value[] {
  if (!Array.isArray(value)) { throw new Error('Expected archive array'); }
  return value as Value[];
}

export function archiveBytes(value: Value | undefined): Uint8Array {
  if (value instanceof Uint8Array) { return value; }
  const items = archiveArray(value) as number[];
  if (!items.every((n: number) => Number.isInteger(n) && n >= 0 && n <= 255)) { throw new Error('Invalid archive data'); }
  return Uint8Array.from(items);
}

export function archiveText(value: Value | undefined): string {
  if (typeof value !== 'string') { throw new Error('Expected archive string'); }
  return value;
}

class BinaryPlist {
  private data: Uint8Array;
  private budget: Budget;
  private limit: number;
  private refWidth: number = 0;
  private offsets: number[] = [];
  private cache: Map<number, Value> = new Map<number, Value>();
  private reading: Set<number> = new Set<number>();

  constructor(data: Uint8Array, budget: Budget) { this.data = data; this.limit = data.length; this.budget = budget; }

  private check(offset: number, count: number): void {
    if (!Number.isSafeInteger(count) || offset < 0 || count < 0 || count > this.limit - offset) {
      throw new Error('Truncated binary plist');
    }
  }

  private uint(offset: number, width: number): number {
    this.check(offset, width);
    if (width < 1 || width > 8) { throw new Error('Invalid integer width'); }
    let n = 0;
    for (let i = 0; i < width; i++) { n = n * 256 + this.data[offset + i]; }
    if (!Number.isSafeInteger(n)) { throw new Error('Plist integer out of range'); }
    return n;
  }

  parse(): Value {
    if (this.data.length < 40 || String.fromCharCode(...this.data.subarray(0, 8)) !== 'bplist00') {
      throw new Error('Invalid binary plist');
    }
    const trailer = this.data.length - 32;
    const width = this.uint(trailer + 6, 1);
    this.refWidth = this.uint(trailer + 7, 1);
    const count = this.uint(trailer + 8, 8);
    const root = this.uint(trailer + 16, 8);
    const table = this.uint(trailer + 24, 8);
    if (width < 1 || width > 8 || this.refWidth < 1 || this.refWidth > 8 || count < 1 ||
      root >= count || table < 8 || table + count * width > trailer) { throw new Error('Invalid plist trailer'); }
    this.budget.consume(count);
    for (let i = 0; i < count; i++) {
      const offset = this.uint(table + i * width, width);
      if (offset < 8 || offset >= table) { throw new Error('Invalid plist offset'); }
      this.offsets.push(offset);
    }
    this.limit = table;
    return this.read(root);
  }

  private read(id: number): Value {
    this.budget.consume(1);
    if (id >= this.offsets.length || this.reading.has(id) || this.reading.size > 128) { throw new Error('Invalid plist reference'); }
    if (this.cache.has(id)) { return this.cache.get(id) as Value; }
    this.reading.add(id);
    try {
      const value = this.object(this.offsets[id]);
      this.cache.set(id, value);
      return value;
    } finally { this.reading.delete(id); }
  }

  private object(offset: number): Value {
    const marker = this.uint(offset, 1);
    const type = marker >> 4;
    const info = marker & 15;
    let start = offset + 1;
    if (type === 0) {
      if (info === 0) { return null; }
      if (info === 8 || info === 9) { return info === 9; }
    }
    if (type === 1) { return this.uint(start, 2 ** info); }
    if (type === 2 && (info === 2 || info === 3)) {
      const width = 2 ** info;
      this.check(start, width);
      const view = new DataView(this.data.buffer, this.data.byteOffset + start, width);
      return width === 4 ? view.getFloat32(0) : view.getFloat64(0);
    }
    if (type === 8) { return new UID(this.uint(start, info + 1)); }
    let count = info;
    if (info === 15) {
      const size = this.uint(start, 1);
      if ((size >> 4) !== 1 || (size & 15) > 3) { throw new Error('Invalid plist length'); }
      const width = 2 ** (size & 15);
      count = this.uint(start + 1, width);
      start += width + 1;
    }
    this.budget.consume(count);
    if (type === 4) { this.check(start, count); return this.data.subarray(start, start + count); }
    if (type === 5 || type === 6) {
      const width = type === 5 ? 1 : 2;
      this.check(start, count * width);
      let value = '';
      for (let i = 0; i < count; i++) {
        const unit = this.uint(start + i * width, width);
        if (width === 1 && unit > 127) { throw new Error('Invalid ASCII data'); }
        value += String.fromCharCode(unit);
      }
      return value;
    }
    if (type === 10) {
      this.check(start, count * this.refWidth);
      const list: Value[] = [];
      for (let i = 0; i < count; i++) { list.push(this.read(this.uint(start + i * this.refWidth, this.refWidth))); }
      return list;
    }
    if (type === 13) {
      this.check(start, 2 * count * this.refWidth);
      const map: Dictionary = new Map<string, Value>();
      for (let i = 0; i < count; i++) {
        const key = archiveText(this.read(this.uint(start + i * this.refWidth, this.refWidth)));
        map.set(key, this.read(this.uint(start + (i + count) * this.refWidth, this.refWidth)));
      }
      return map;
    }
    throw new Error('Unsupported plist type');
  }
}

class KeyedArchive {
  private objects: Value[];
  private budget: Budget;
  private resolving: Set<number> = new Set<number>();
  constructor(objects: Value[], budget: Budget) { this.objects = objects; this.budget = budget; }

  resolve(value: Value | undefined, depth: number = 0): Value {
    this.budget.consume(1);
    if (depth > 128 || value === undefined) { throw new Error('Invalid archive nesting'); }
    if (typeof value === 'string' || value instanceof Uint8Array) { this.budget.consume(value.length); return value; }
    if (value instanceof UID) { return this.resolveId(value.value, depth + 1); }
    if (Array.isArray(value)) { return (value as Value[]).map((v: Value) => this.resolve(v, depth + 1)); }
    if (value instanceof Map) {
      const map: Dictionary = new Map<string, Value>();
      (value as Dictionary).forEach((v: Value, k: string) => { this.budget.consume(k.length); map.set(k, this.resolve(v, depth + 1)); });
      return map;
    }
    return value;
  }

  private resolveId(id: number, depth: number): Value {
    if (id === 0) { return null; }
    if (id >= this.objects.length || this.resolving.has(id)) { throw new Error('Invalid archive UID'); }
    this.resolving.add(id);
    try {
      const raw = this.objects[id];
      if (!(raw instanceof Map)) { return this.resolve(raw, depth); }
      const map = archiveMap(raw);
      const ref = map.get('$class');
      if (!(ref instanceof UID)) { throw new Error('Missing archive class'); }
      const className = archiveText(archiveMap(this.objects[ref.value]).get('$classname'));
      if (['NSDictionary', 'NSMutableDictionary'].includes(className)) {
        const keys = archiveArray(this.resolve(map.get('NS.keys'), depth));
        const values = archiveArray(this.resolve(map.get('NS.objects'), depth));
        if (keys.length !== values.length) { throw new Error('Invalid dictionary lengths'); }
        const result: Dictionary = new Map<string, Value>();
        for (let i = 0; i < keys.length; i++) { result.set(archiveText(keys[i]), values[i]); }
        return result;
      }
      if (['NSArray', 'NSMutableArray', 'NSSet', 'NSMutableSet'].includes(className)) { return this.resolve(map.get('NS.objects'), depth); }
      if (['NSData', 'NSMutableData'].includes(className)) { return archiveBytes(this.resolve(map.get('NS.data') ?? map.get('NS.bytes'), depth)); }
      if (['NSString', 'NSMutableString'].includes(className)) { return this.resolve(map.get('NS.string'), depth); }
      if (className === 'NSDate') { return this.resolve(map.get('NS.time'), depth); }
      if (className === 'ACOTPAccount' || className === 'ACOTPFolder') {
        const result: Dictionary = new Map<string, Value>();
        map.forEach((v: Value, k: string) => {
          if (k !== '$class') { this.budget.consume(k.length); result.set(k, this.resolve(v, depth)); }
        });
        return result;
      }
      throw new Error('Unsupported archive class');
    } finally { this.resolving.delete(id); }
  }
}

export function unarchive(data: Uint8Array): Map<string, Value> {
  const budget = new Budget(data.length);
  const archive = archiveMap(new BinaryPlist(data, budget).parse());
  if (archive.get('$archiver') !== 'NSKeyedArchiver') { throw new Error('Invalid keyed archive'); }
  const reader = new KeyedArchive(archiveArray(archive.get('$objects')), budget);
  return archiveMap(reader.resolve(archiveMap(archive.get('$top')).get('root')));
}
