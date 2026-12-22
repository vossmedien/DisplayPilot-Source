import { useCallback, useEffect, useRef, useState } from "react";
import type { DeviceRecord, HubAPI, Readiness } from "../lib/api";
import { APIError, formatBytes, formatDate } from "../lib/api";
import type { Locale } from "../lib/i18n";
import { errorMessage } from "../lib/i18n";

export function SettingsScreen({ api, locale, setLocale, t }: { api: HubAPI; locale: Locale; setLocale: (locale: Locale) => void; t: (key: string) => string }) {
  const [devices, setDevices] = useState<DeviceRecord[]>([]);
  const [readiness, setReadiness] = useState<Readiness | null>(null);
  const [pairing, setPairing] = useState<{ code: string; expiresAt: string } | null>(null);
  const [version, setVersion] = useState("—");
  const [notice, setNotice] = useState("");
  const [loadingSettings, setLoadingSettings] = useState(true);
  const [workingAction, setWorkingAction] = useState<string | null>(null);
  const actionInFlight = useRef(false);
  const loadGeneration = useRef(0);

  const beginAction = (action: string): boolean => {
    if (actionInFlight.current) return false;
    actionInFlight.current = true;
    setWorkingAction(action);
    return true;
  };
  const endAction = () => {
    actionInFlight.current = false;
    setWorkingAction(null);
  };

  const load = useCallback(async () => {
    const generation = ++loadGeneration.current;
    setLoadingSettings(true);
    try {
      const [deviceValue, readinessValue, versionValue] = await Promise.all([
        api.get<{ devices: DeviceRecord[] }>("/api/v1/devices"),
        api.readiness(),
        api.get<{ version: string }>("/api/v1/version")
      ]);
      if (generation !== loadGeneration.current) return;
      setDevices(deviceValue.devices); setReadiness(readinessValue);
      setVersion(versionValue.version);
    } catch (cause) {
      if (generation === loadGeneration.current) {
        setNotice(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
      }
    } finally {
      if (generation === loadGeneration.current) setLoadingSettings(false);
    }
  }, [api, locale]);
  useEffect(() => { void load(); }, [load]);

  const createPairing = async () => {
    if (!beginAction("pairing")) return;
    setNotice("");
    try { setPairing(await api.mutate("/api/v1/pairing-codes", "POST")); }
    catch (cause) { setNotice(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale)); }
    finally { endAction(); }
  };
  const revokeDevice = async (device: DeviceRecord) => {
    if (!beginAction(`revoke:${device.id}`)) return;
    setNotice("");
    try {
      await api.mutate(`/api/v1/devices/${device.id}`, "DELETE");
      await load();
    } catch (cause) {
      setNotice(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale));
    } finally {
      endAction();
    }
  };

  const settingsBusy = loadingSettings || workingAction !== null;

  return <div className="screen-stack" aria-busy={loadingSettings}>
    <header className="screen-header"><div><p className="eyebrow">Hub {version}</p><h1>{t("settings")}</h1></div></header>
    {notice && <p className="form-notice" role="alert">{notice}</p>}
    <div className="settings-grid">
      <section className="settings-card full"><div className="section-heading"><div><p className="eyebrow">DisplayPilot</p><h2>{t("pairing")}</h2></div><button type="button" disabled={settingsBusy} onClick={() => void createPairing()}>{workingAction === "pairing" ? t("working") : t("createCode")}</button></div>
        {pairing && <div className="pairing-code" role="status"><strong>{pairing.code}</strong><span>{formatDate(pairing.expiresAt, locale)}</span></div>}
        <h3>{t("devices")}</h3>
        <ul className="device-list">{devices.map((device) => <li key={device.id}><span><strong>{device.displayName}</strong><small>{t("build")} {device.appBuild} · {formatDate(device.lastSeenAt, locale)}</small></span><span className="button-row"><span className={`status-chip ${device.revokedAt ? "warning" : "ready"}`}>{device.revokedAt ? t("revoked") : t("ready")}</span><button type="button" className="danger-quiet" disabled={Boolean(device.revokedAt) || settingsBusy} onClick={() => void revokeDevice(device)}>{workingAction === `revoke:${device.id}` ? t("working") : t("revoke")}</button></span></li>)}</ul>
        {devices.length === 0 && <p className="empty-copy">—</p>}
      </section>

      <section className="settings-card"><div className="section-heading"><div><p className="eyebrow">{t("health")}</p><h2>{t("storage")}</h2></div><span className={`status-chip ${readiness?.ready ? "ready" : "warning"}`}>{readiness?.ready ? t("ready") : t("attention")}</span></div>
        <dl className="health-list"><div><dt>{t("database")}</dt><dd>{readiness?.database ?? "—"}</dd></div><div><dt>{t("migrations")}</dt><dd>{readiness ? `${readiness.migrations.appliedVersion}/${readiness.migrations.expectedVersion}` : "—"}</dd></div><div><dt>{t("free")}</dt><dd>{readiness ? formatBytes(readiness.mediaStorage.freeBytes, locale) : "—"}</dd></div><div><dt>{t("total")}</dt><dd>{readiness ? formatBytes(readiness.mediaStorage.totalBytes, locale) : "—"}</dd></div></dl>
      </section>
      <section className="settings-card"><h2>{t("language")}</h2><div className="segmented" role="group" aria-label={t("language")}><button type="button" aria-pressed={locale === "de"} onClick={() => setLocale("de")}>{t("german")}</button><button type="button" aria-pressed={locale === "en"} onClick={() => setLocale("en")}>{t("english")}</button></div></section>
    </div>
  </div>;
}
