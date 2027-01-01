import { fileIo as fs } from '@kit.CoreFileKit';

const CHUNK_SIZE: number = 1024 * 1024;
const MAX_BACKUP_SIZE: number = 32 * CHUNK_SIZE;

export class ImportFileReader {
  static async read(uri: string): Promise<Uint8Array> {
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const size = (await fs.stat(file.fd)).size;
      if (!Number.isSafeInteger(size) || size <= 0 || size > MAX_BACKUP_SIZE) {
        throw new Error('Invalid backup size');
      }
      const bytes = new Uint8Array(size);
      const chunk = new ArrayBuffer(Math.min(CHUNK_SIZE, size));
      let offset: number = 0;
      while (offset < size) {
        const length = Math.min(chunk.byteLength, size - offset);
        const count = await fs.read(file.fd, chunk, { length: length });
        // A valid entry can end at a short read. Never parse a partial backup.
        if (!Number.isInteger(count) || count <= 0 || count > length) {
          throw new Error('Incomplete import file');
        }
        bytes.set(new Uint8Array(chunk, 0, count), offset);
        offset += count;
      }
      return bytes;
    } finally {
      await fs.close(file);
    }
  }
}
