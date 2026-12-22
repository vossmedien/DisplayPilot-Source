import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { ReactNode, SubmitEvent } from "react";
import { DashboardScreen } from "./DashboardScreen";
import { SettingsScreen } from "./SettingsScreen";
import { TrashScreen } from "./TrashScreen";
import { VideoDetailScreen } from "./VideoDetailScreen";
import { VideoLibrary } from "./VideoLibrary";
import { VideoPlayer } from "./VideoPlayer";
import { APIError, HubAPI, request } from "../lib/api";
import type { HubStatus, PublicShare } from "../lib/api";
import { errorMessage, useLocale } from "../lib/i18n";
import type { Locale } from "../lib/i18n";
import { parseHubRoute } from "../lib/router";
import type { HubRoute as Route } from "../lib/router";

type Bootstrap =
  | { kind: "loading" }
  | { kind: "error"; message: string }
  | { kind: "ready"; status: HubStatus; csrfToken: string };

export default function HubAccess() {
  const { locale, setLocale, t } = useLocale();
  const [route, setRoute] = useState<Route>(() => readRoute());
  const [bootstrap, setBootstrap] = useState<Bootstrap>({ kind: "loading" });
  const [loggingOut, setLoggingOut] = useState(false);
  const main = useRef<HTMLElement>(null);
  const logoutInFlight = useRef(false);

  useEffect(() => {
    const changed = () => setRoute(readRoute());
    window.addEventListener("hashchange", changed);
    return () => window.removeEventListener("hashchange", changed);
  }, []);
  useEffect(() => { main.current?.focus(); }, [route]);

  const load = useCallback(async () => {
    if (route.kind === "share") return;
    try {
      const csrf = await request<{ csrfToken: string }>("/api/v1/auth/csrf");
      const status = await request<HubStatus>("/api/v1/system/status");
      setBootstrap({ kind: "ready", status, csrfToken: csrf.csrfToken });
    } catch {
      setBootstrap({ kind: "error", message: t("hubUnreachable") });
    }
  }, [route.kind, t]);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => {
    const expired = () => { void load(); };
    window.addEventListener("displaypilot-session-expired", expired);
    return () => window.removeEventListener("displaypilot-session-expired", expired);
  }, [load]);

  const navigate = useCallback((path: string) => {
    window.location.hash = path.startsWith("/") ? path : `/${path}`;
  }, []);
  const csrfToken = bootstrap.kind === "ready" ? bootstrap.csrfToken : "";
  const api = useMemo(() => new HubAPI(csrfToken), [csrfToken]);

  if (route.kind === "share") {
    return <ShareScreen key={route.token} token={route.token} seconds={route.seconds} locale={locale} setLocale={setLocale} t={t} />;
  }
  if (bootstrap.kind === "loading") return <Centered><p aria-busy="true">{t("loading")}</p></Centered>;
  if (bootstrap.kind === "error") return <Centered><div role="alert"><h1>{t("product")}</h1><p>{bootstrap.message}</p><button type="button" onClick={() => void load()}>{t("retry")}</button></div></Centered>;
  if (bootstrap.status.setupRequired) return <AccessForm mode="setup" csrfToken={bootstrap.csrfToken} locale={locale} setLocale={setLocale} t={t} onReady={load} />;
  if (!bootstrap.status.authenticated) return <AccessForm mode="login" csrfToken={bootstrap.csrfToken} locale={locale} setLocale={setLocale} t={t} onReady={load} />;

  const logout = async () => {
    if (logoutInFlight.current) return;
    logoutInFlight.current = true;
    setLoggingOut(true);
    try { await api.mutate("/api/v1/auth/logout", "POST"); }
    catch { /* Reloading auth state below is authoritative. */ }
    finally {
      await load();
      logoutInFlight.current = false;
      setLoggingOut(false);
    }
  };
  return (
    <div className="app-shell">
      <a className="skip-link" href="#hub-main" onClick={(event) => { event.preventDefault(); main.current?.focus(); }}>{t("skip")}</a>
      <aside className="sidebar">
        <a className="brand" href="#/dashboard" aria-label={t("product")}><Logo /><span>DisplayPilot<small>Video Hub</small></span></a>
        <nav aria-label={t("mainNavigation")}>
          <Nav href="#/dashboard" active={route.kind === "dashboard"}>⌂ <span>{t("dashboard")}</span></Nav>
          <Nav href="#/videos" active={route.kind === "videos" || route.kind === "video"}>▶ <span>{t("videos")}</span></Nav>
          <Nav href="#/trash" active={route.kind === "trash"}>⌫ <span>{t("trash")}</span></Nav>
          <Nav href="#/settings" active={route.kind === "settings"}>⚙ <span>{t("settings")}</span></Nav>
        </nav>
        <div className="sidebar-footer"><span className="admin-avatar">{bootstrap.status.adminEmail?.slice(0, 1).toUpperCase()}</span><span><strong>{bootstrap.status.adminEmail}</strong><button type="button" disabled={loggingOut} onClick={() => void logout()}>{loggingOut ? t("working") : t("logout")}</button></span></div>
      </aside>
      <main id="hub-main" className="app-main" ref={main} tabIndex={-1}>
        {route.kind === "dashboard" && <DashboardScreen api={api} locale={locale} t={t} navigate={navigate} />}
        {route.kind === "videos" && <VideoLibrary api={api} locale={locale} t={t} importInitially={route.import} navigate={navigate} />}
        {route.kind === "video" && <VideoDetailScreen key={route.videoID} api={api} videoID={route.videoID} initialSeconds={route.seconds} locale={locale} t={t} navigate={navigate} />}
        {route.kind === "trash" && <TrashScreen api={api} locale={locale} t={t} />}
        {route.kind === "settings" && <SettingsScreen api={api} locale={locale} setLocale={setLocale} t={t} />}
      </main>
    </div>
  );
}

function AccessForm({ mode, csrfToken, locale, setLocale, t, onReady }: { mode: "setup" | "login"; csrfToken: string; locale: Locale; setLocale: (locale: Locale) => void; t: (key: string) => string; onReady: () => Promise<void> }) {
  const [working, setWorking] = useState(false);
  const [notice, setNotice] = useState("");
  const submissionInFlight = useRef(false);
  const submit = async (event: SubmitEvent<HTMLFormElement>) => {
    event.preventDefault(); setNotice("");
    if (submissionInFlight.current) return;
    const form = new FormData(event.currentTarget);
    const password = String(form.get("password") ?? "");
    if (mode === "setup" && password !== String(form.get("passwordConfirmation") ?? "")) {
      setNotice(t("passwordsMismatch")); return;
    }
    submissionInFlight.current = true;
    setWorking(true);
    try {
      await new HubAPI(csrfToken).mutate(`/api/v1/${mode === "setup" ? "setup" : "auth/login"}`, "POST", {
        email: String(form.get("email") ?? ""),
        password,
        ...(mode === "setup" ? { setupToken: String(form.get("setupToken") ?? "") } : {})
      });
      await onReady();
    } catch (cause) { setNotice(cause instanceof APIError ? errorMessage(cause.code, locale) : errorMessage("unknown", locale)); }
    finally { submissionInFlight.current = false; setWorking(false); }
  };
  return <div className="access-shell"><section className="access-brand"><Logo /><p className="eyebrow">{t("privateMedia")}</p><h1>{t("product")}</h1><p>{t("hubPitch")}</p></section><section className="access-card" aria-labelledby="access-title"><div className="access-toolbar segmented compact" role="group" aria-label={t("language")}><button type="button" aria-pressed={locale === "de"} onClick={() => setLocale("de")}>DE</button><button type="button" aria-pressed={locale === "en"} onClick={() => setLocale("en")}>EN</button></div><h2 id="access-title">{t(mode === "setup" ? "setupTitle" : "loginTitle")}</h2><p>{t(mode === "setup" ? "setupText" : "loginText")}</p><form className="form-stack" aria-busy={working} onSubmit={(event) => void submit(event)}><fieldset className="form-fields" disabled={working}>{mode === "setup" && <label>{t("setupToken")}<input name="setupToken" type="password" autoComplete="off" minLength={32} maxLength={256} required autoFocus /><small>{t("setupTokenHelp")}</small></label>}<label>{t("email")}<input name="email" type="email" autoComplete="username" maxLength={254} required autoFocus={mode === "login"} /></label><label>{t("password")}<input name="password" type="password" autoComplete={mode === "setup" ? "new-password" : "current-password"} minLength={12} maxLength={256} required /></label>{mode === "setup" && <label>{t("passwordRepeat")}<input name="passwordConfirmation" type="password" autoComplete="new-password" minLength={12} maxLength={256} required /></label>}<button type="submit">{working ? t("working") : t(mode === "setup" ? "setup" : "login")}</button></fieldset>{notice && <p className="form-notice" role="alert">{notice}</p>}</form></section></div>;
}

function ShareScreen({ token, seconds, locale, setLocale, t }: { token: string; seconds: number; locale: Locale; setLocale: (locale: Locale) => void; t: (key: string) => string }) {
  const [share, setShare] = useState<PublicShare | null>(null);
  const [passwordRequired, setPasswordRequired] = useState(false);
  const [errorCode, setErrorCode] = useState("");
  const [loading, setLoading] = useState(true);
  const access = useCallback(async (password?: string) => {
    setLoading(true);
    setShare(null);
    setPasswordRequired(false);
    setErrorCode("");
    try {
      const value = await request<Omit<PublicShare, "deepLinkBase">>("/api/v1/public/shares/access", {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Share ${token}` },
        body: JSON.stringify(password ? { password } : {})
      });
      setShare({ ...value, deepLinkBase: `/#/share/${token}?t=` }); setPasswordRequired(false);
    } catch (cause) {
      if (cause instanceof APIError && cause.code === "share_password_invalid") setPasswordRequired(true);
      else setErrorCode(cause instanceof APIError ? cause.code : "unknown");
    } finally { setLoading(false); }
  }, [token]);
  useEffect(() => { void access(); }, [access]);
  return <div className="share-shell"><header className="share-header"><a className="brand" href="/" aria-label={t("product")}><Logo /><span>DisplayPilot<small>Video Hub</small></span></a><div className="segmented compact"><button type="button" aria-pressed={locale === "de"} onClick={() => setLocale("de")}>DE</button><button type="button" aria-pressed={locale === "en"} onClick={() => setLocale("en")}>EN</button></div></header><main className="share-main">
    {loading && !share && <p className="loading-row">{t("loading")}</p>}
    {passwordRequired && <form className="share-password" onSubmit={(event) => { event.preventDefault(); void access(String(new FormData(event.currentTarget).get("password") ?? "")); }}><h1>{t("shareProtected")}</h1><label>{t("password")}<input type="password" name="password" autoFocus required /></label><button type="submit">{t("openVideo")}</button></form>}
    {errorCode && <section className="empty-state" role="alert"><h1>{errorMessage(errorCode, locale)}</h1></section>}
    {share && <><header className="public-video-heading"><p className="eyebrow">{share.language.toUpperCase()} · R{share.mediaRevision}</p><h1>{share.title}</h1><p>{share.description}</p></header><VideoPlayer assets={share.assets} transcript={share.transcript} chapters={share.chapters} initialSeconds={seconds} language={share.language} title={share.title} chaptersLabel={t("chapters")} transcriptLabel={t("transcript")} captionsLabel={t("captions")} previousLabel={t("previous")} nextLabel={t("next")} playbackInterruptedLabel={t("playbackInterrupted")} resumePlaybackLabel={t("resumePlayback")} deepLinkBase={share.deepLinkBase} copyLinkLabel={t("copyAtCurrentTime")} copiedLabel={t("copied")} /></>}
  </main></div>;
}

function Nav({ href, active, children }: { href: string; active: boolean; children: ReactNode }) {
  return <a href={href} className={active ? "active" : ""} aria-current={active ? "page" : undefined}>{children}</a>;
}

function Centered({ children }: { children: ReactNode }) { return <main className="centered-state">{children}</main>; }

function Logo() { return <span className="logo-mark" aria-hidden="true"><i /><i /><i /></span>; }

function readRoute(): Route {
  return parseHubRoute(window.location.hash, window.location.origin);
}
