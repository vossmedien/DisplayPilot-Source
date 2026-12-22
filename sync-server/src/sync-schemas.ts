import { z } from "zod";

const identifier = z.string().uuid().transform((value) => value.toLowerCase());
const hash = z.string().regex(/^[0-9a-f]{64}$/);
const base64 = (maximum: number) => z.string().min(1).max(maximum).regex(/^[A-Za-z0-9+/]*={0,2}$/);
const base64URL = z.string().min(22).max(256).regex(/^[A-Za-z0-9_-]+$/);
const publicKey = base64(512);
const encryptedAlias = base64(1_024);

export const keyEnvelopeSchema = z.object({
  ephemeralPublicKeyDER: publicKey,
  ciphertext: base64(8_192)
});

export const createGroupSchema = z.object({
  groupIdentifier: identifier,
  deviceIdentifier: identifier,
  deviceCredentialHash: hash,
  recoveryCredentialHash: hash,
  signingPublicKeyDER: publicKey,
  agreementPublicKeyDER: publicKey,
  encryptedAlias,
  appVersion: z.string().trim().min(1).max(40)
});

export const recoveryJoinSchema = z.object({
  groupIdentifier: identifier,
  recoveryCredential: base64URL,
  deviceIdentifier: identifier,
  deviceCredentialHash: hash,
  signingPublicKeyDER: publicKey,
  agreementPublicKeyDER: publicKey,
  encryptedAlias,
  appVersion: z.string().trim().min(1).max(40),
  keyEpoch: z.number().int().positive()
});

export const pairingStartSchema = z.object({ pairingSecretHash: hash });
export const pairingLookupSchema = z.object({
  sessionIdentifier: identifier,
  pairingSecret: base64URL
});
export const pairingJoinSchema = pairingLookupSchema.extend({
  joinReceiptHash: hash,
  proposedDeviceIdentifier: identifier,
  proposedDeviceCredentialHash: hash,
  signingPublicKeyDER: publicKey,
  agreementPublicKeyDER: publicKey,
  encryptedAlias,
  proof: base64(256),
  safetyFingerprint: z.string().regex(/^[0-9A-F]{4}( [0-9A-F]{4}){3}$/),
  appVersion: z.string().trim().min(1).max(40)
});
export const pairingStatusSchema = z.object({
  sessionIdentifier: identifier,
  joinReceipt: base64URL
});
export const pairingSessionSchema = z.object({ sessionIdentifier: identifier });
export const pairingApprovalSchema = pairingSessionSchema.extend({
  proposedDeviceIdentifier: identifier,
  keyEnvelope: keyEnvelopeSchema,
  encryptedAlias
});

export const renameSyncDeviceSchema = z.object({ encryptedAlias });
export const revokeSyncDeviceSchema = z.object({
  deviceIdentifier: identifier,
  nextKeyEpoch: z.number().int().positive(),
  nextRecoveryCredentialHash: hash,
  envelopes: z.array(z.object({ deviceIdentifier: identifier, envelope: keyEnvelopeSchema })).max(100)
});

export const encryptedRecordSchema = z.object({
  version: z.number().int().min(1).max(10),
  recordName: z.string().min(1).max(180).regex(/^[A-Za-z0-9._-]+$/),
  entityKind: z.enum([
    "collection", "smartCollection", "snippet", "historyItem", "device", "handoff",
    "protectedVaultRecord"
  ]),
  modifiedAt: z.iso.datetime(),
  logicalClock: z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER),
  originDeviceTag: z.string().min(1).max(180).regex(/^[A-Za-z0-9_-]+$/),
  isDeleted: z.boolean(),
  encryptedPayload: base64(46_000_000),
  keyEpoch: z.number().int().positive(),
  recordSignature: base64(256)
});
export const relayRecordSchema = z.object({
  record: encryptedRecordSchema,
  signerDeviceIdentifier: identifier,
  signingPublicKeyDER: publicKey,
  revision: z.number().int().nonnegative().nullable().optional()
});
export const pushSyncRecordsSchema = z.object({
  idempotencyKey: identifier,
  records: z.array(relayRecordSchema).min(1).max(200).refine(
    (records) => new Set(records.map((entry) => entry.record.recordName)).size === records.length,
    "record names must be unique within a push"
  )
});
export const syncRecordChannelSchema = z.enum(["library", "protectedVault"]);
export const pullSyncRecordsSchema = z.object({
  cursor: z.number().int().nonnegative(),
  limit: z.number().int().min(1).max(200),
  channel: syncRecordChannelSchema.default("library")
});
export const acknowledgeSyncRecordsSchema = z.object({
  cursor: z.number().int().nonnegative(),
  channel: syncRecordChannelSchema.default("library")
});
export const syncEmptySchema = z.object({ ok: z.boolean() });

export type RelayRecordInput = z.infer<typeof relayRecordSchema>;
export type SyncRecordChannel = z.infer<typeof syncRecordChannelSchema>;
