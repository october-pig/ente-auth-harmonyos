/** Host shim for `@kit.CoreFileKit` — file/picker APIs are device-only. */
function deviceOnly(name) {
  return () => {
    throw new Error(`DEVICE_ONLY: ${name} is not available in the host harness`);
  };
}
export const picker = {
  DocumentViewPicker: class {
    select = deviceOnly('DocumentViewPicker.select');
    save = deviceOnly('DocumentViewPicker.save');
  },
};
export const fileIo = {
  open: deviceOnly('fileIo.open'),
  read: deviceOnly('fileIo.read'),
  write: deviceOnly('fileIo.write'),
  stat: deviceOnly('fileIo.stat'),
  fsync: deviceOnly('fileIo.fsync'),
  close: deviceOnly('fileIo.close'),
  openSync: deviceOnly('fileIo.openSync'),
  readSync: deviceOnly('fileIo.readSync'),
  writeSync: deviceOnly('fileIo.writeSync'),
  closeSync: deviceOnly('fileIo.closeSync'),
  statSync: deviceOnly('fileIo.statSync'),
};
export class BackupExtensionAbility {}
export class BundleVersion {}
export default { picker, fileIo, BackupExtensionAbility, BundleVersion };
// Populated only by tests that inject a document provider.
export const fileUri = { FileUri: deviceOnly('fileUri.FileUri') };
export const fileShare = {};
