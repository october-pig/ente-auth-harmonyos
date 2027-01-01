import { assert, assertBytes, assertEquals, describe, it } from '../framework.mjs';
import { fileIo, fileUri } from '../shims/kit-corefile.mjs';
import { ImportService } from '../gen/entry/src/main/ets/services/ImportService.ts';
import { Configuration } from '../gen/entry/src/main/ets/account/Configuration.ts';
import { CodeStore } from '../gen/entry/src/main/ets/store/CodeStore.ts';
import { Preferences } from '../gen/entry/src/main/ets/storage/Preferences.ts';
import { EnteExport } from '../gen/entry/src/main/ets/services/EnteExport.ts';
import { LocalBackup } from '../gen/entry/src/main/ets/services/LocalBackup.ts';

const MiB = 1024 * 1024;
// @ohos.file.fs.d.ts: read defaults to the descriptor position and returns actual bytes.
// Short, invalid and rejected reads are injected faults, not device measurements.
async function readFixture(input, { size = input.length, partial = Infinity, fault } = {}) {
  const { ImportFileReader } = await import('../gen/entry/src/main/ets/storage/ImportFileReader.ts');
  const saved = { ...fileIo };
  let position = 0, closed = 0, reads = 0;
  Object.assign(fileIo, {
    OpenMode: { READ_ONLY: 0 },
    async open(uri, mode) { assertEquals(mode, 0); return { fd: 7 }; },
    async stat() { if (fault === 'stat') throw new Error('stat failed'); return { size }; },
    async read(fd, buffer, options) {
      reads++;
      const length = options?.length ?? buffer.byteLength;
      assert(fd === 7 && length <= MiB && length <= size - position);
      if (fault === 'read') throw new Error('read failed');
      if (fault === 'overflow') return length + 1;
      if (fault === 'fraction') return 0.5;
      const count = Math.min(input.length - position, length, partial);
      new Uint8Array(buffer).set(input.subarray(position, position + count));
      position += count;
      return count;
    },
    async close(file) {
      await new Promise(resolve => setImmediate(resolve));
      assertEquals(file.fd, 7);
      closed++;
      if (fault === 'close') throw new Error('close failed');
    },
  });
  try {
    let bytes, error;
    try { bytes = await ImportFileReader.read('synthetic'); } catch (e) { error = e; }
    assertEquals(closed, 1);
    return { bytes, error, reads };
  } finally {
    for (const key of Object.keys(fileIo)) delete fileIo[key];
    Object.assign(fileIo, saved);
  }
}

describe('Asynchronous import reader', () => {
  it('continues after a short read ending on a complete entry', async () => {
    const line = 'otpauth://totp/test:first?secret=JBSWY3DPEHPK3PXP\n';
    const input = new TextEncoder().encode(line + line.replace('first', 'second'));
    const { bytes, reads } = await readFixture(input, { partial: line.length });
    assert(reads > 1);
    assertBytes(bytes, input);
    assertEquals(ImportService.parsePlainText(new TextDecoder().decode(bytes)).length, 2);
  });
  it('keeps binary bytes intact across the 1 MiB boundary', async () => {
    const input = Uint8Array.from({ length: MiB + 13 }, (_, i) => i % 251);
    const { bytes, reads } = await readFixture(input);
    assertEquals(reads, 2);
    assertBytes(bytes, input);
  });
  it('rejects an early EOF instead of passing a prefix to the importer', async () => {
    const result = await readFixture(Uint8Array.of(1, 2), { size: 4 });
    assert(result.error && !result.bytes);
    assertEquals(result.reads, 2);
  });
  it('rejects invalid sizes before issuing a read', async () => {
    for (const size of [0, -1, NaN, 1.5, 32 * MiB + 1]) {
      const result = await readFixture(new Uint8Array(), { size });
      assert(result.error && !result.bytes);
      assertEquals(result.reads, 0);
    }
  });
  for (const fault of ['stat', 'read', 'overflow', 'fraction', 'close']) {
    it('fails and closes exactly once on ' + fault, async () => {
      const result = await readFixture(Uint8Array.of(7), { fault });
      assert(result.error && !result.bytes);
    });
  }
});

// TEST MODEL ASSUMPTION: a Download provider denies rename but accepts new files.
// Observe completion order, including failure while flushing the second file.
async function downloadBackup(failFlush) {
  const events = [];
  const files = new Set();
  const restore = [];
  function patch(target, changes) {
    for (const [key, value] of Object.entries(changes)) {
      const previous = Object.getOwnPropertyDescriptor(target, key);
      restore.push(() => previous ? Object.defineProperty(target, key, previous) : delete target[key]);
      target[key] = value;
    }
  }
  const tick = () => new Promise(resolve => setImmediate(resolve));
  try {
    patch(Preferences, {
      async getBool() { return true; },
      async getString() { return undefined; },
      async getStringOr() { return '/synthetic'; },
      async setString(key) { events.push(key); },
    });
    patch(Configuration.instance, { async getBackupPassword() { return 'synthetic'; } });
    patch(CodeStore.instance, { async getAllCodes() { return [{ toOTPAuthUrlFormat: () => '"fixture"' }]; } });
    patch(EnteExport, { async encryptContent() { return 'ciphertext'; } });
    patch(fileUri, { FileUri: class { constructor(uri) { this.path = uri; } } });
    patch(fileIo, {
      OpenMode: { CREATE: 64, WRITE_ONLY: 1, NOFOLLOW: 131072 },
      async access(path) { return files.has(path); },
      async open(path) { files.add(path); return { fd: path.endsWith('.tmp') ? 1 : 2 }; },
      async write(fd, buffer) {
        assertEquals(new TextDecoder().decode(buffer), 'ciphertext');
        events.push('write' + fd);
        return buffer.byteLength;
      },
      async fsync(fd) {
        await tick();
        events.push('flush' + fd);
        if (fd === 2 && failFlush) throw new Error('synthetic flush failure');
      },
      async close(file) { await tick(); events.push('close' + file.fd); },
      async rename() { events.push('rename'); throw Object.assign(new Error('denied'), { code: 13900012 }); },
      async unlink(path) { await tick(); files.delete(path); events.push(path.endsWith('.tmp') ? 'removeTemp' : 'removeFinal'); },
      async listFile() { events.push('list'); return []; },
    });
    let error;
    try { await LocalBackup.run(false); } catch (e) { error = e; }
    return { events, error, files };
  } finally {
    for (const undo of restore.reverse()) undo();
  }
}

describe('Download backup fallback', () => {
  const writes = ['write1', 'flush1', 'close1', 'rename', 'write2', 'flush2', 'close2'];
  it('marks the day only after both files close and cleanup completes', async () => {
    const { events, error, files } = await downloadBackup(false);
    assert(!error);
    assertEquals(events, [...writes, 'removeTemp', 'list', 'lastBackupDay']);
    assertEquals(files.size, 1);
  });
  it('removes both files and leaves the day retryable after a failed flush', async () => {
    const { events, error, files } = await downloadBackup(true);
    assertEquals(error?.message, 'synthetic flush failure');
    assertEquals(events, [...writes, 'removeFinal', 'removeTemp']);
    assertEquals(files.size, 0);
  });
});
