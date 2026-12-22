// Two-device end-to-end flow against a running relay (Compose stack by default).
import assert from "node:assert/strict";
import {
  createCipheriv,
  createDecipheriv,
  createHash,
  createHmac,
  createPublicKey,
  diffieHellman,
  generateKeyPairSync,
  hkdfSync,
  randomBytes,
  randomUUID,
  sign,
  verify
} from "node:crypto";
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { join, resolve, sep } from "node:path";

const baseURL = (process.env.DISPLAYPILOT_SYNC_E2E_BASE_URL ?? "http://127.0.0.1:8790").replace(/\/$/, "");
const localDatabaseURL = process.env.DISPLAYPILOT_SYNC_E2E_LOCAL_DATABASE_URL;
const localBlobDirectory = process.env.DISPLAYPILOT_SYNC_E2E_LOCAL_BLOB_DIRECTORY;
const localAPILog = process.env.DISPLAYPILOT_SYNC_E2E_LOCAL_API_LOG;
if (localDatabaseURL) {
  const database = new URL(localDatabaseURL);
  assert.equal(database.protocol, "postgres:");
  assert(["127.0.0.1", "localhost", "[::1]"].includes(database.hostname));
  assert.equal(database.pathname, "/displaypilot_sync_test");
  assert(localBlobDirectory && resolve(localBlobDirectory).startsWith(`/private/tmp${sep}`));
  assert(localAPILog && resolve(localAPILog).startsWith(`/private/tmp${sep}`));
}
const markerPrefix = `DISPLAYPILOT_E2E_CLEAR_${randomUUID().replaceAll("-", "")}`;
const plaintextMarkers = [
  `${markerPrefix}_SNIPPET`,
  `${markerPrefix}_UPDATED`,
  `${markerPrefix}_COLLECTION`,
  `${markerPrefix}_HISTORY`,
  `${markerPrefix}_OFFLINE`,
  `${markerPrefix}_ROTATED`
];

function makeDevice() {
  const signingKeys = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  const agreementKeys = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  return {
    id: randomUUID(),
    credential: randomBytes(32).toString("base64url"),
    signingKeys,
    agreementKeys,
    signingPublic: signingKeys.publicKey.export({ format: "der", type: "spki" }).toString("base64"),
    agreementPublic: agreementKeys.publicKey.export({ format: "der", type: "spki" }).toString("base64"),
    cursor: 0,
    syncsHistory: false,
    keys: new Map()
  };
}

async function request(path, body, headers = {}, expected = 200) {
  const response = await fetch(`${baseURL}/${path}`, {
    method: "POST",
    headers: { "content-type": "application/json", accept: "application/json", ...headers },
    body: typeof body === "string" ? body : JSON.stringify(body)
  });
  const payload = await response.json();
  assert.equal(response.status, expected, `${path}: ${response.status} ${JSON.stringify(payload)}`);
  return payload;
}

const relayToken = process.env.RELAY_ACCESS_TOKEN;
assert(relayToken, "set RELAY_ACCESS_TOKEN to the token of the relay under test");
const relayHeaders = { "x-displaypilot-relay-token": relayToken };

async function bootstrap(path, body) {
  return request(path, body, relayHeaders, 201);
}

function signedDeviceRequest(device, path, body, nonce = randomUUID()) {
  const raw = JSON.stringify(body);
  const timestamp = String(Math.floor(Date.now() / 1_000));
  const canonical = Buffer.from([
    "POST", `/${path}`, timestamp, nonce, createHash("sha256").update(raw).digest("hex")
  ].join("\n"));
  return {
    raw,
    headers: {
      authorization: `Device ${device.id}.${device.credential}`,
      "x-displaypilot-timestamp": timestamp,
      "x-displaypilot-nonce": nonce,
      "x-displaypilot-signature": sign("sha256", canonical, device.signingKeys.privateKey).toString("base64url")
    }
  };
}

async function asDevice(device, path, body, expected = 200) {
  const signed = signedDeviceRequest(device, path, body);
  return request(path, signed.raw, signed.headers, expected);
}

function derivePairingKey(local, remotePublicKey, secret, sessionIdentifier) {
  const shared = diffieHellman({ privateKey: local.agreementKeys.privateKey, publicKey: remotePublicKey });
  return Buffer.from(hkdfSync(
    "sha256",
    shared,
    secret,
    Buffer.from(`DisplayPilot.Pairing.v1|${sessionIdentifier.toLowerCase()}`),
    32
  ));
}

function seal(plaintext, key, context) {
  const nonce = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", key, nonce);
  cipher.setAAD(Buffer.from(context));
  const ciphertext = Buffer.concat([cipher.update(plaintext), cipher.final()]);
  return Buffer.concat([nonce, ciphertext, cipher.getAuthTag()]);
}

function open(combined, key, context) {
  const nonce = combined.subarray(0, 12);
  const tag = combined.subarray(combined.length - 16);
  const decipher = createDecipheriv("aes-256-gcm", key, nonce);
  decipher.setAAD(Buffer.from(context));
  decipher.setAuthTag(tag);
  return Buffer.concat([decipher.update(combined.subarray(12, -16)), decipher.final()]);
}

function wrapBundle(bundle, recipient, keyEpoch) {
  const ephemeral = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  const shared = diffieHellman({ privateKey: ephemeral.privateKey, publicKey: recipient.agreementKeys.publicKey });
  const key = Buffer.from(hkdfSync(
    "sha256",
    shared,
    Buffer.from(bundle.groupIdentifier),
    Buffer.from(`DisplayPilot.KeyEnvelope.v1|${keyEpoch}`),
    32
  ));
  return {
    ephemeralPublicKeyDER: ephemeral.publicKey.export({ format: "der", type: "spki" }).toString("base64"),
    ciphertext: seal(
      Buffer.from(JSON.stringify(bundle)),
      key,
      `DisplayPilot.KeyEnvelope.v1|${bundle.groupIdentifier}|${keyEpoch}`
    ).toString("base64")
  };
}

function unwrapBundle(envelope, recipient, groupIdentifier, keyEpoch) {
  const remote = createPublicKey({
    key: Buffer.from(envelope.ephemeralPublicKeyDER, "base64"),
    format: "der",
    type: "spki"
  });
  const shared = diffieHellman({ privateKey: recipient.agreementKeys.privateKey, publicKey: remote });
  const key = Buffer.from(hkdfSync(
    "sha256",
    shared,
    Buffer.from(groupIdentifier),
    Buffer.from(`DisplayPilot.KeyEnvelope.v1|${keyEpoch}`),
    32
  ));
  return JSON.parse(open(
    Buffer.from(envelope.ciphertext, "base64"),
    key,
    `DisplayPilot.KeyEnvelope.v1|${groupIdentifier}|${keyEpoch}`
  ).toString("utf8"));
}

function recordCanonical(value) {
  return Buffer.from([
    "DisplayPilot.RecordSignature.v1",
    String(value.version), value.recordName, value.entityKind,
    String(Math.floor(new Date(value.modifiedAt).getTime() / 1_000)),
    String(value.logicalClock), value.originDeviceTag, value.isDeleted ? "1" : "0",
    String(value.keyEpoch),
    createHash("sha256").update(Buffer.from(value.encryptedPayload, "base64")).digest("base64url")
  ].join("\n"));
}

function makeRecord(device, name, entityKind, logicalClock, plaintext, keyEpoch = 1, isDeleted = false) {
  if (entityKind === "historyItem" && !device.syncsHistory) return null;
  const key = device.keys.get(keyEpoch);
  assert(key, `device ${device.id} lacks key epoch ${keyEpoch}`);
  const payload = Buffer.isBuffer(plaintext) ? plaintext : Buffer.from(String(plaintext));
  const encryptedPayload = seal(payload, key, `DisplayPilot.Record.v1|${name}|${entityKind}|${keyEpoch}`);
  const value = {
    version: 1,
    recordName: name,
    entityKind,
    modifiedAt: new Date(Math.floor(Date.now() / 1_000) * 1_000).toISOString(),
    logicalClock,
    originDeviceTag: createHash("sha256").update(device.id).digest("base64url").slice(0, 24),
    isDeleted,
    encryptedPayload: encryptedPayload.toString("base64"),
    keyEpoch
  };
  return {
    record: {
      ...value,
      recordSignature: sign("sha256", recordCanonical(value), device.signingKeys.privateKey).toString("base64")
    },
    signerDeviceIdentifier: device.id,
    signingPublicKeyDER: device.signingPublic,
    revision: null
  };
}

function decryptRecord(device, wire) {
  const key = device.keys.get(wire.record.keyEpoch);
  assert(key, `device ${device.id} lacks key epoch ${wire.record.keyEpoch}`);
  return open(
    Buffer.from(wire.record.encryptedPayload, "base64"),
    key,
    `DisplayPilot.Record.v1|${wire.record.recordName}|${wire.record.entityKind}|${wire.record.keyEpoch}`
  );
}

async function push(device, records, idempotencyKey = randomUUID()) {
  return asDevice(device, "v1/sync/records/push", { idempotencyKey, records });
}

async function pull(device) {
  const response = await asDevice(device, "v1/sync/records/pull", { cursor: device.cursor, limit: 200 });
  device.cursor = response.cursor;
  await asDevice(device, "v1/sync/records/acknowledge", { cursor: response.cursor });
  return response.records;
}

function dockerCompose(args, encoding = "utf8") {
  return execFileSync("docker", ["compose", ...args], {
    cwd: process.cwd(),
    encoding,
    maxBuffer: 128 * 1024 * 1024
  });
}

function localQuery(query) {
  return execFileSync("psql", ["-At", "-d", localDatabaseURL, "-c", query], { encoding: "utf8" });
}

function validatedUUID(value, label) {
  assert.equal(typeof value, "string", `${label} must be a UUID string`);
  assert.match(
    value,
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i,
    `${label} must be a canonical UUID`
  );
  return value.toLowerCase();
}

function assertRelayCannotSee(secrets) {
  const surfaces = localDatabaseURL ? [
    execFileSync("pg_dump", ["--data-only", "--no-owner", "--no-privileges", "-d", localDatabaseURL]),
    execFileSync("tar", ["-C", localBlobDirectory, "-cf", "-", "."]),
    readFileSync(localAPILog)
  ] : [
    dockerCompose([
      "exec", "-T", "postgres", "pg_dump", "--data-only", "--no-owner", "--no-privileges",
      "-U", "displaypilot_sync", "displaypilot_sync"
    ], null),
    dockerCompose([
      "exec", "-T", "sync-server", "tar", "-C", "/var/lib/displaypilot/sync-blobs", "-cf", "-", "."
    ], null),
    Buffer.from(dockerCompose(["logs", "--no-color", "sync-server"]))
  ];
  for (const secret of secrets) {
    const needle = Buffer.from(secret);
    assert(surfaces.every((surface) => !surface.includes(needle)), `relay exposed plaintext or key material: ${secret}`);
  }
}

const first = makeDevice();
const second = makeDevice();
const groupIdentifier = randomUUID();
const groupKey1 = randomBytes(32);
const namingKey = randomBytes(32);
const recoveryCredential = randomBytes(32).toString("base64url");
const bundle1 = {
  groupIdentifier,
  groupKey: groupKey1.toString("base64"),
  namingKey: namingKey.toString("base64"),
  recoveryCredential,
  keyEpoch: 1
};
first.keys.set(1, groupKey1);

const ready = await fetch(`${baseURL}/health/ready`);
assert.equal(ready.status, 200);
assert.deepEqual(await ready.json(), { status: "ready" });
await request("v1/sync/bootstrap/check", { ok: true }, {}, 401);
await request("v1/sync/bootstrap/check", { ok: true }, { "x-displaypilot-relay-token": `${relayToken}x` }, 401);
await request("v1/sync/bootstrap/check", { ok: true }, relayHeaders, 200);
await request("v1/sync/groups/create", {}, {}, 401);
const createGroupBody = {
  groupIdentifier,
  deviceIdentifier: first.id,
  deviceCredentialHash: createHash("sha256").update(first.credential).digest("hex"),
  recoveryCredentialHash: createHash("sha256").update(recoveryCredential).digest("hex"),
  signingPublicKeyDER: first.signingPublic,
  agreementPublicKeyDER: first.agreementPublic,
  encryptedAlias: randomBytes(64).toString("base64"),
  appVersion: "e2e"
};
await request("v1/sync/groups/create", createGroupBody, {}, 401);
const created = await bootstrap("v1/sync/groups/create", createGroupBody);
assert.deepEqual(created, { groupIdentifier, keyEpoch: 1 });

const replay = signedDeviceRequest(first, "v1/sync/devices/list", { ok: true });
await request("v1/sync/devices/list", replay.raw, replay.headers);
await request("v1/sync/devices/list", replay.raw, replay.headers, 409);

const pairingSecret = randomBytes(32);
const pairing = await asDevice(first, "v1/sync/pairing/start", {
  pairingSecretHash: createHash("sha256").update(pairingSecret.toString("base64url")).digest("hex")
}, 201);
await request("v1/sync/pairing/lookup", {
  sessionIdentifier: pairing.sessionIdentifier,
  pairingSecret: randomBytes(32).toString("base64url")
}, {}, 401);
const lookup = await request("v1/sync/pairing/lookup", {
  sessionIdentifier: pairing.sessionIdentifier,
  pairingSecret: pairingSecret.toString("base64url")
});
assert.equal(lookup.groupIdentifier, groupIdentifier);

const pairKey = derivePairingKey(second, first.agreementKeys.publicKey, pairingSecret, pairing.sessionIdentifier);
const encryptedAlias = seal(
  Buffer.from("Independent Mac B"),
  pairKey,
  `DisplayPilot.Pairing.Alias.v1|${pairing.sessionIdentifier}`
);
const joinReceipt = randomBytes(32).toString("base64url");
const proofData = Buffer.concat([
  Buffer.from(`DisplayPilot.Pairing.Proof.v1\n${pairing.sessionIdentifier}\n${second.id}\n`),
  Buffer.from(second.signingPublic, "base64"),
  Buffer.from(second.agreementPublic, "base64"),
  encryptedAlias
]);
const proof = createHmac("sha256", pairKey).update(proofData).digest();
const fingerprintBytes = createHmac("sha256", pairKey)
  .update("DisplayPilot.Pairing.Safety.v1")
  .digest()
  .subarray(0, 8);
const safetyFingerprint = Array.from({ length: 4 }, (_, index) =>
  fingerprintBytes.subarray(index * 2, index * 2 + 2).toString("hex").toUpperCase()
).join(" ");
const joinBody = {
  sessionIdentifier: pairing.sessionIdentifier,
  pairingSecret: pairingSecret.toString("base64url"),
  joinReceiptHash: createHash("sha256").update(joinReceipt).digest("hex"),
  proposedDeviceIdentifier: second.id,
  proposedDeviceCredentialHash: createHash("sha256").update(second.credential).digest("hex"),
  signingPublicKeyDER: second.signingPublic,
  agreementPublicKeyDER: second.agreementPublic,
  encryptedAlias: encryptedAlias.toString("base64"),
  proof: proof.toString("base64"),
  safetyFingerprint,
  appVersion: "e2e"
};
await request("v1/sync/pairing/join", joinBody, {}, 401);
await request("v1/sync/pairing/join", joinBody, relayHeaders, 201);
await request("v1/sync/pairing/join", joinBody, relayHeaders, 409);
const pendingStatus = await request("v1/sync/pairing/status", {
  sessionIdentifier: pairing.sessionIdentifier,
  joinReceipt
});
assert.equal(pendingStatus.status, "pending");
assert.equal(pendingStatus.keyEnvelope, undefined);

const incoming = await asDevice(first, "v1/sync/pairing/poll", { sessionIdentifier: pairing.sessionIdentifier });
assert.equal(incoming.request.proof, proof.toString("base64"));
assert.equal(incoming.request.safetyFingerprint, safetyFingerprint);
assert.equal(open(
  Buffer.from(incoming.request.encryptedAlias, "base64"),
  pairKey,
  `DisplayPilot.Pairing.Alias.v1|${pairing.sessionIdentifier}`
).toString(), "Independent Mac B");

const envelope1 = wrapBundle(bundle1, second, 1);
const approvedAlias = randomBytes(64).toString("base64");
await asDevice(first, "v1/sync/pairing/approve", {
  sessionIdentifier: pairing.sessionIdentifier,
  proposedDeviceIdentifier: second.id,
  keyEnvelope: envelope1,
  encryptedAlias: approvedAlias
});
await asDevice(first, "v1/sync/pairing/approve", {
  sessionIdentifier: pairing.sessionIdentifier,
  proposedDeviceIdentifier: second.id,
  keyEnvelope: envelope1,
  encryptedAlias: approvedAlias
}, 409);
const approved = await request("v1/sync/pairing/status", {
  sessionIdentifier: pairing.sessionIdentifier,
  joinReceipt
});
assert.equal(approved.status, "approved");
const unwrapped1 = unwrapBundle(approved.keyEnvelope, second, groupIdentifier, 1);
assert.deepEqual(unwrapped1, bundle1);
const membersAfterApproval = await asDevice(second, "v1/sync/devices/list", { ok: true });
assert.equal(
  membersAfterApproval.members.find((member) => member.id === second.id)?.encryptedAlias,
  approvedAlias
);
second.keys.set(1, Buffer.from(unwrapped1.groupKey, "base64"));
const tamperedEnvelope = structuredClone(approved.keyEnvelope);
tamperedEnvelope.ciphertext = `${tamperedEnvelope.ciphertext.slice(0, -4)}AAAA`;
assert.throws(() => unwrapBundle(tamperedEnvelope, second, groupIdentifier, 1));

const expiringSecret = randomBytes(32);
const expiring = await asDevice(first, "v1/sync/pairing/start", {
  pairingSecretHash: createHash("sha256").update(expiringSecret.toString("base64url")).digest("hex")
}, 201);
const expiringSessionIdentifier = validatedUUID(expiring.sessionIdentifier, "pairing session identifier");
if (localDatabaseURL) localQuery(
  `UPDATE sync_pairing_sessions SET expires_at = now() - interval '1 second' WHERE id = '${expiringSessionIdentifier}'`
);
else dockerCompose([
  "exec", "-T", "postgres", "psql", "-U", "displaypilot_sync", "-d", "displaypilot_sync", "-c",
  `UPDATE sync_pairing_sessions SET expires_at = now() - interval '1 second' WHERE id = '${expiringSessionIdentifier}'`
]);
await request("v1/sync/pairing/lookup", {
  sessionIdentifier: expiring.sessionIdentifier,
  pairingSecret: expiringSecret.toString("base64url")
}, {}, 410);

const initialName = `dp1_snippet_${randomUUID().replaceAll("-", "")}`;
const initialPlaintext = Buffer.from(plaintextMarkers[0]);
const initial = makeRecord(first, initialName, "snippet", 1, initialPlaintext);
const idempotencyKey = randomUUID();
const initialPush = await push(first, [initial], idempotencyKey);
assert.deepEqual(await push(first, [initial], idempotencyKey), initialPush);
let received = await pull(second);
let wire = received.find((entry) => entry.record.recordName === initialName);
assert(wire);
assert(decryptRecord(second, wire).equals(initialPlaintext));
assert(verify(
  "sha256",
  recordCanonical(wire.record),
  first.signingKeys.publicKey,
  Buffer.from(wire.record.recordSignature, "base64")
));

const updated = makeRecord(second, initialName, "snippet", 2, plaintextMarkers[1]);
await push(second, [updated]);
received = await pull(first);
wire = received.find((entry) => entry.record.recordName === initialName && entry.record.logicalClock === 2);
assert(wire);
assert.equal(decryptRecord(first, wire).toString(), plaintextMarkers[1]);

const collectionName = `dp1_collection_${randomUUID().replaceAll("-", "")}`;
const collectionPlaintext = Buffer.concat([Buffer.from(plaintextMarkers[2]), randomBytes(800 * 1_024)]);
await push(first, [makeRecord(first, collectionName, "collection", 1, collectionPlaintext)]);
received = await pull(second);
wire = received.find((entry) => entry.record.recordName === collectionName);
assert(wire);
assert(decryptRecord(second, wire).equals(collectionPlaintext));

const historyName = `dp1_history_${randomUUID().replaceAll("-", "")}`;
assert.equal(makeRecord(first, historyName, "historyItem", 1, plaintextMarkers[3]), null);
assert((await pull(second)).every((entry) => entry.record.entityKind !== "historyItem"));
first.syncsHistory = true;
await push(first, [makeRecord(first, historyName, "historyItem", 1, plaintextMarkers[3])]);
received = await pull(second);
wire = received.find((entry) => entry.record.recordName === historyName);
assert(wire);
assert.equal(decryptRecord(second, wire).toString(), plaintextMarkers[3]);

const offlineNames = [0, 1].map(() => `dp1_snippet_${randomUUID().replaceAll("-", "")}`);
const offlineQueue = offlineNames.map((name, index) =>
  makeRecord(second, name, "snippet", 1, `${plaintextMarkers[4]}_${index}`));
const offlineKey = randomUUID();
const offlinePush = await push(second, offlineQueue, offlineKey);
assert.deepEqual(await push(second, offlineQueue, offlineKey), offlinePush);
received = await pull(first);
assert.equal(received.filter((entry) => offlineNames.includes(entry.record.recordName)).length, 2);

const conflictName = `dp1_snippet_${randomUUID().replaceAll("-", "")}`;
await Promise.all([
  push(first, [makeRecord(first, conflictName, "snippet", 10, "older")]),
  push(second, [makeRecord(second, conflictName, "snippet", 11, "newer")])
]);
received = await pull(first);
wire = received.find((entry) => entry.record.recordName === conflictName);
assert(wire);
assert.equal(wire.record.logicalClock, 11);
assert.equal(decryptRecord(first, wire).toString(), "newer");

const tombstone = makeRecord(first, initialName, "snippet", 3, "deleted", 1, true);
await push(first, [tombstone]);
const firstDeletion = (await pull(first)).find((entry) => entry.record.recordName === initialName);
const secondDeletion = (await pull(second)).find((entry) => entry.record.recordName === initialName);
assert.equal(firstDeletion.record.isDeleted, true);
assert.equal(secondDeletion.record.isDeleted, true);

const groupKey2 = randomBytes(32);
const recoveryCredential2 = randomBytes(32).toString("base64url");
const bundle2 = {
  ...bundle1,
  groupKey: groupKey2.toString("base64"),
  recoveryCredential: recoveryCredential2,
  keyEpoch: 2
};
const envelope2 = wrapBundle(bundle2, first, 2);
await asDevice(first, "v1/sync/devices/revoke", {
  deviceIdentifier: second.id,
  nextKeyEpoch: 2,
  nextRecoveryCredentialHash: createHash("sha256").update(recoveryCredential2).digest("hex"),
  envelopes: [{ deviceIdentifier: first.id, envelope: envelope2 }]
});
const currentKey = await asDevice(first, "v1/sync/keys/current", { ok: true });
assert.deepEqual(unwrapBundle(currentKey.envelope, first, groupIdentifier, 2), bundle2);
first.keys.set(2, groupKey2);
await asDevice(second, "v1/sync/records/pull", { cursor: second.cursor, limit: 200 }, 401);

const rotatedName = `dp1_snippet_${randomUUID().replaceAll("-", "")}`;
await push(first, [makeRecord(first, rotatedName, "snippet", 1, plaintextMarkers[5], 2)]);
received = await pull(first);
wire = received.find((entry) => entry.record.recordName === rotatedName);
assert(wire);
assert.throws(() => open(
  Buffer.from(wire.record.encryptedPayload, "base64"),
  groupKey1,
  `DisplayPilot.Record.v1|${rotatedName}|snippet|2`
));

const third = makeDevice();
third.keys.set(2, groupKey2);
await bootstrap("v1/sync/groups/recover", {
  groupIdentifier,
  recoveryCredential: recoveryCredential2,
  deviceIdentifier: third.id,
  deviceCredentialHash: createHash("sha256").update(third.credential).digest("hex"),
  signingPublicKeyDER: third.signingPublic,
  agreementPublicKeyDER: third.agreementPublic,
  encryptedAlias: randomBytes(64).toString("base64"),
  appVersion: "e2e",
  keyEpoch: 2
});
received = await pull(third);
wire = received.find((entry) => entry.record.recordName === rotatedName);
assert(wire);
assert.equal(decryptRecord(third, wire).toString(), plaintextMarkers[5]);

assertRelayCannotSee([
  ...plaintextMarkers,
  groupKey1.toString("base64"),
  groupKey1.toString("hex"),
  groupKey2.toString("base64"),
  groupKey2.toString("hex"),
  recoveryCredential,
  recoveryCredential2,
  relayToken
]);

await asDevice(first, "v1/sync/groups/delete", { ok: true });
await asDevice(first, "v1/sync/devices/list", { ok: true }, 401);
await asDevice(third, "v1/sync/devices/list", { ok: true }, 401);
const remainingQuery = `SELECT (SELECT count(*) FROM sync_groups WHERE id='${groupIdentifier}') || '|' ||
          (SELECT count(*) FROM sync_devices WHERE group_id='${groupIdentifier}') || '|' ||
          (SELECT count(*) FROM sync_pairing_sessions WHERE group_id='${groupIdentifier}') || '|' ||
          (SELECT count(*) FROM sync_key_envelopes WHERE group_id='${groupIdentifier}') || '|' ||
          (SELECT count(*) FROM sync_records WHERE group_id='${groupIdentifier}');`;
const remaining = (localDatabaseURL ? localQuery(remainingQuery) : dockerCompose([
  "exec", "-T", "postgres", "psql", "-At", "-U", "displaypilot_sync", "-d", "displaypilot_sync", "-c",
  remainingQuery
])).trim();
assert.equal(remaining, "0|0|0|0|0");
if (localDatabaseURL) {
  assert.equal(existsSync(join(localBlobDirectory, groupIdentifier)), false);
} else dockerCompose([
  "exec", "-T", "sync-server", "sh", "-c", `test ! -e /var/lib/displaypilot/sync-blobs/${groupIdentifier}`
]);

process.stdout.write(
  "DisplayPilot Device Sync live E2E: PASS (two isolated clients, pairing, E2EE, content, history, offline, conflict, tombstone, revoke, rotation, recovery, deletion, plaintext scan)\n"
);
