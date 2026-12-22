import { createHash, createPublicKey, verify } from "node:crypto";
import type { RelayRecordInput } from "./sync-schemas.js";

export function decodePayload(input: RelayRecordInput): Buffer {
  return Buffer.from(input.record.encryptedPayload, "base64");
}

export function verifyRelayRecord(
  input: RelayRecordInput,
  deviceID: string,
  signingPublicKey: string
): boolean {
  if (input.signerDeviceIdentifier !== deviceID || input.signingPublicKeyDER !== signingPublicKey) return false;
  try {
    const key = createPublicKey({
      key: Buffer.from(signingPublicKey, "base64"),
      format: "der",
      type: "spki"
    });
    return verify(
      "sha256",
      canonicalRecord(input),
      key,
      Buffer.from(input.record.recordSignature, "base64")
    );
  } catch {
    return false;
  }
}

export function canonicalRecord(input: RelayRecordInput): Buffer {
  const record = input.record;
  const seconds = signedModifiedAtMilliseconds(record.modifiedAt) / 1_000;
  const digest = createHash("sha256").update(decodePayload(input)).digest("base64url");
  return Buffer.from([
    "DisplayPilot.RecordSignature.v1",
    String(record.version),
    record.recordName,
    record.entityKind,
    String(seconds),
    String(record.logicalClock),
    record.originDeviceTag,
    record.isDeleted ? "1" : "0",
    String(record.keyEpoch),
    digest
  ].join("\n"));
}

export function isIncomingNewer(input: RelayRecordInput, existing: Record<string, unknown>): boolean {
  const incoming = input.record;
  const existingClock = Number(existing.logical_clock);
  if (incoming.logicalClock !== existingClock) return incoming.logicalClock > existingClock;
  const incomingTime = signedModifiedAtMilliseconds(incoming.modifiedAt);
  const existingTime = signedModifiedAtMilliseconds(Number(existing.modified_at_ms));
  if (incomingTime !== existingTime) return incomingTime > existingTime;
  return incoming.originDeviceTag > String(existing.origin_device_tag);
}

// RecordSignature.v1 signs whole seconds. Conflict resolution and persistence must
// consume the exact same precision so an untrusted relay cannot alter ordering by
// changing unsigned fractional digits in the ISO timestamp.
export function signedModifiedAtMilliseconds(value: string | number): number {
  const milliseconds = typeof value === "number" ? value : new Date(value).getTime();
  return Math.floor(milliseconds / 1_000) * 1_000;
}

export function wireRecord(row: Record<string, unknown>, payload: Buffer) {
  return {
    record: {
      version: Number(row.schema_version),
      recordName: row.record_name,
      entityKind: row.entity_kind,
      modifiedAt: new Date(signedModifiedAtMilliseconds(Number(row.modified_at_ms))).toISOString(),
      logicalClock: Number(row.logical_clock),
      originDeviceTag: row.origin_device_tag,
      isDeleted: Boolean(row.is_deleted),
      encryptedPayload: payload.toString("base64"),
      keyEpoch: Number(row.key_epoch),
      recordSignature: row.record_signature
    },
    signerDeviceIdentifier: row.signer_device_id,
    signingPublicKeyDER: row.signing_public_key,
    revision: Number(row.revision)
  };
}
