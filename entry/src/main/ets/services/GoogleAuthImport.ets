/**
 * GoogleAuthImport — parses `otpauth-migration://offline?data=...` URIs.
 * Mirrors upstream google_auth_qr_parser.dart + models/protos/googleauth.pb.dart
 * (protobuf schema exact; base32 encode via Base32; padding stripped).
 */
import { util } from '@kit.ArkTS';
import { Code } from '../models/Code';
import { OtpType, OtpAlgorithm } from '../otp/OtpTypes';
import { Base32 } from '../otp/Base32';

const b64: util.Base64Helper = new util.Base64Helper();

// protobuf wire types
const WIRE_VARINT = 0;
const WIRE_FIXED64 = 1;
const WIRE_LEN = 2;
const WIRE_FIXED32 = 5;

// MigrationPayload.OtpParameters field numbers
const FIELD_SECRET = 1;   // bytes
const FIELD_NAME = 2;     // string
const FIELD_ISSUER = 3;   // string
const FIELD_ALGORITHM = 4; // enum (varint)
const FIELD_DIGITS = 5;   // enum (varint)
const FIELD_TYPE = 6;     // enum (varint)
const FIELD_COUNTER = 7;  // int64 (varint)

// MigrationPayload fields
const FIELD_OTP_PARAMETERS = 1; // repeated message
const FIELD_BATCH_SIZE = 3;     // int32
const FIELD_BATCH_INDEX = 4;    // int32
const FIELD_BATCH_ID = 5;       // int32

interface ProtoField {
  field: number;
  wire: number;
  varint: number;
  bytes: Uint8Array;
}

class ProtoCursor {
  offset: number = 0;
  readonly data: Uint8Array;
  constructor(data: Uint8Array) { this.data = data; }

  readVarint(): bigint {
    let value = 0n;
    for (let shift = 0; shift <= 63 && this.offset < this.data.length; shift += 7) {
      const byte = this.data[this.offset++];
      if (shift === 63 && byte > 1) { break; }
      value |= BigInt(byte & 127) << BigInt(shift);
      if (byte < 128) { return value; }
    }
    throw new Error('Invalid protobuf integer');
  }
}

function parseProto(bytes: Uint8Array): ProtoField[] {
  const fields: ProtoField[] = [];
  const cursor = new ProtoCursor(bytes);
  while (cursor.offset < bytes.length) {
    const key = Number(cursor.readVarint());
    if (!Number.isSafeInteger(key) || key < 8 || key > 0xffffffff) { throw new Error('Invalid field'); }
    const field = Math.floor(key / 8);
    const wire = key % 8;
    const entry: ProtoField = { field: field, wire: wire, varint: 0, bytes: new Uint8Array(0) };
    if (wire === WIRE_VARINT) {
      const value = cursor.readVarint();
      entry.varint = Number(BigInt.asIntN(64, value));
      if (!Number.isSafeInteger(entry.varint)) { throw new Error('Integer out of range'); }
    } else {
      let length: number;
      if (wire === WIRE_LEN) { length = Number(cursor.readVarint()); }
      else if (wire === WIRE_FIXED32) { length = 4; }
      else if (wire === WIRE_FIXED64) { length = 8; }
      else { throw new Error('Unsupported wire type'); }
      if (!Number.isSafeInteger(length) || length > bytes.length - cursor.offset) { throw new Error('Invalid field length'); }
      entry.bytes = bytes.subarray(cursor.offset, cursor.offset + length);
      cursor.offset += length;
    }
    fields.push(entry);
  }
  return fields;
}

function protoString(fields: ProtoField[], fieldNum: number): string {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].field === fieldNum && fields[i].wire === WIRE_LEN) {
      return new util.TextDecoder().decodeWithStream(fields[i].bytes);
    }
  }
  return '';
}

function protoVarint(fields: ProtoField[], fieldNum: number, def: number): number {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].field === fieldNum && fields[i].wire === WIRE_VARINT) {
      return fields[i].varint;
    }
  }
  return def;
}

function protoBytes(fields: ProtoField[], fieldNum: number): Uint8Array | undefined {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].field === fieldNum && fields[i].wire === WIRE_LEN) {
      return fields[i].bytes;
    }
  }
  return undefined;
}

export interface GoogleMigration {
  codes: Code[];
  batchSize: number;
  batchIndex: number;
  batchId: number;
}

export class GoogleMigrationTracker {
  private batchId?: number;
  batchSize: number = 0;
  private parts: Map<number, Code[]> = new Map<number, Code[]>();
  received(): number { return this.parts.size; }

  add(frame: GoogleMigration): Code[] | undefined {
    if (this.batchId !== undefined && (this.batchId !== frame.batchId || this.batchSize !== frame.batchSize)) {
      throw new Error('Different Google Authenticator export');
    }
    if (frame.batchSize === 0) { return frame.codes; }
    if (frame.batchSize < 0 || frame.batchIndex < 0 || frame.batchIndex >= frame.batchSize) {
      throw new Error('Invalid Google Authenticator batch');
    }
    this.batchId = frame.batchId;
    this.batchSize = frame.batchSize;
    if (!this.parts.has(frame.batchIndex)) { this.parts.set(frame.batchIndex, frame.codes); }
    if (this.parts.size !== frame.batchSize) { return undefined; }
    let all: Code[] = [];
    for (let i = 0; i < frame.batchSize; i++) { all = all.concat(this.parts.get(i) as Code[]); }
    this.parts.clear();
    this.batchSize = 0;
    this.batchId = undefined;
    return all;
  }
}

export class GoogleAuthImport {
  /**
   * Parses the migration URI (percent-decoded data → base64 → protobuf).
   * Returns Codes grouped by (batchIndex) order; throws on MD5/invalid input.
   */
  static importFromMigrationUri(uri: string): Code[] {
    return GoogleAuthImport.parseMigration(uri).codes;
  }

  static parseMigration(uri: string): GoogleMigration {
    const prefix = 'otpauth-migration://offline?data=';
    if (!uri.startsWith(prefix)) { throw new Error('Invalid migration URI'); }
    const data = decodeURIComponent(uri.slice(prefix.length));
    if (!data.length || !/^[A-Za-z0-9+/]+={0,2}$/.test(data)) { throw new Error('Invalid migration data'); }
    const payload: Uint8Array = b64.decodeSync(data);
    const rootFields: ProtoField[] = parseProto(payload);

    const entries: Code[] = [];
    for (let i = 0; i < rootFields.length; i++) {
      if (rootFields[i].field !== FIELD_OTP_PARAMETERS || rootFields[i].wire !== WIRE_LEN) {
        continue;
      }
      const entry = parseProto(rootFields[i].bytes);
      const secretBytes: Uint8Array | undefined = protoBytes(entry, FIELD_SECRET);
      if (secretBytes === undefined) {
        continue;
      }
      const secret: string = Base32.encode(secretBytes).replace(/=+$/, '');
      const name = encodeURIComponent(protoString(entry, FIELD_NAME));
      const issuer = encodeURIComponent(protoString(entry, FIELD_ISSUER));
      const algorithmEnum: number = protoVarint(entry, FIELD_ALGORITHM, 0);
      const digitsEnum: number = protoVarint(entry, FIELD_DIGITS, 0);
      const typeEnum: number = protoVarint(entry, FIELD_TYPE, 0);
      const counter: number = protoVarint(entry, FIELD_COUNTER, 0);

      if (algorithmEnum === 4) { // ALGORITHM_MD5
        throw new Error('GoogleAuthImport: MD5 is not supported');
      }
      const algorithm: OtpAlgorithm = algorithmEnum === 2 ? OtpAlgorithm.sha256 :
        (algorithmEnum === 3 ? OtpAlgorithm.sha512 : OtpAlgorithm.sha1);
      const digits: number = digitsEnum === 2 ? 8 : 6;
      const kind: OtpType = typeEnum === 1 ? OtpType.hotp : OtpType.totp;
      let raw: string;
      if (kind === OtpType.hotp) {
        raw = `otpauth://hotp/${issuer}:${name}?secret=${secret}&issuer=${issuer}` +
          `&algorithm=${algorithm.toString().toUpperCase()}&digits=${digits}&counter=${counter}`;
      } else {
        raw = `otpauth://totp/${issuer}:${name}?secret=${secret}&issuer=${issuer}` +
          `&algorithm=${algorithm.toString().toUpperCase()}&digits=${digits}&period=30`;
      }
      entries.push(Code.fromOTPAuthUrl(raw));
    }
    return { codes: entries, batchId: protoVarint(rootFields, FIELD_BATCH_ID, 0),
      batchSize: protoVarint(rootFields, FIELD_BATCH_SIZE, 0), batchIndex: protoVarint(rootFields, FIELD_BATCH_INDEX, 0) };
  }
}