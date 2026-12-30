import { fileIo as fs } from '@kit.CoreFileKit';

/** SDK fs.write returns actual bytes written; omitted length means full buffer.
 * Own the descriptor here so every successful open is paired with a close.
 */
export class ExportFileWriter {
  static async write(uri: string, bytes: Uint8Array): Promise<void> {
    const file: fs.File = await fs.open(uri, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      let offset: number = 0;
      while (offset < bytes.length) {
        // slice creates an exact-size buffer (including byteOffset/subarray inputs).
        const chunk: Uint8Array = bytes.slice(offset, Math.min(bytes.length, offset + (1 << 20)));
        const written: number = await fs.write(file.fd, chunk.buffer as ArrayBuffer);
        if (!Number.isInteger(written) || written <= 0 || written > chunk.length) {
          throw new Error('Export file write made no valid progress');
        }
        offset += written;
      }
      await fs.fsync(file.fd);
    } finally {
      await fs.close(file);
    }
  }
}
