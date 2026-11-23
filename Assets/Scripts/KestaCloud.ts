/**
 * KestaCloud: the Lens's connection to Kesta's backend (Firebase Auth + Firestore REST).
 *
 * Owns: the Lens's own anonymous Firebase user (its uid is the lensUid), kept between
 * sessions by storing the refresh token in Lens persistent storage; ID-token refresh; and
 * small Firestore helpers (get, create-only, delete).
 * Config: KestaFirebaseConfig.ts (committed empty, filled locally). While empty, every
 * call fails with "not-configured" and nothing leaves the device.
 * Must not: log the API key, ID token or refresh token.
 * Note: on Specs, internet access turns off the camera feed (see the design brief's risks).
 */

import {KESTA_FIREBASE_CONFIG} from "./KestaFirebaseConfig"
import {FsValue} from "./KestaFirestore"

export interface FirebaseConfig {
  projectId: string
  apiKey: string
}

export type CloudErrorKind = "not-configured" | "offline" | "denied" | "conflict" | "failed"

export class CloudError extends Error {
  constructor(readonly kind: CloudErrorKind, detail: string) {
    super(kind + ": " + detail)
  }
}

/** The Firebase config, or null while its values are empty. */
export function loadFirebaseConfig(): FirebaseConfig | null {
  const c = KESTA_FIREBASE_CONFIG
  if (c && c.projectId && c.apiKey) return {projectId: c.projectId, apiKey: c.apiKey}
  return null
}

const REFRESH_TOKEN_KEY = "kesta.lensRefreshToken"
/** Refresh the ID token this long before it expires. */
const TOKEN_MARGIN_SEC = 60

export class KestaCloud {
  private internet: InternetModule = require("LensStudio:InternetModule")
  private idToken = ""
  private tokenExpiresAt = 0
  private _uid = ""
  private signingIn: Promise<void> | null = null

  constructor(private config: FirebaseConfig | null = loadFirebaseConfig()) {}

  get isConfigured(): boolean {
    return this.config !== null
  }

  /** The Lens's own uid (lensUid). Empty until signed in. */
  get uid(): string {
    return this._uid
  }

  /** Sign in (or refresh) as the Lens's anonymous user. Safe to call often. */
  async ensureSignedIn(): Promise<void> {
    if (!this.config) throw new CloudError("not-configured", "No Firebase config on this Lens")
    if (this.idToken && getTime() < this.tokenExpiresAt - TOKEN_MARGIN_SEC) return
    if (!this.signingIn) {
      this.signingIn = this.signIn(this.config).finally(() => {
        this.signingIn = null
      })
    }
    return this.signingIn
  }

  /** GET a document's decoded-ready `fields`, or null when it doesn't exist. */
  async getDoc(path: string): Promise<any | null> {
    const res = await this.request("GET", this.docUrl(path))
    if (res.status === 404) return null
    if (res.status !== 200) throw await this.httpError(res)
    const doc = await res.json()
    return doc.fields ?? {}
  }

  /** Create a document only if it doesn't exist. serverTime fields get REQUEST_TIME. */
  async createDoc(path: string, fields: Record<string, FsValue>, serverTime: string[] = []): Promise<void> {
    const config = this.config as FirebaseConfig
    const body = {
      writes: [
        {
          update: {name: "projects/" + config.projectId + "/databases/(default)/documents/" + path, fields},
          currentDocument: {exists: false},
          updateTransforms: serverTime.map((f) => ({fieldPath: f, setToServerValue: "REQUEST_TIME"})),
        },
      ],
    }
    const res = await this.request("POST", this.baseUrl() + ":commit", body)
    if (res.status !== 200) throw await this.httpError(res)
  }

  async deleteDoc(path: string): Promise<void> {
    const res = await this.request("DELETE", this.docUrl(path))
    if (res.status !== 200 && res.status !== 404) throw await this.httpError(res)
  }

  /** Forget this Lens's identity (a new anonymous user next time). For tests and unlinking. */
  forgetIdentity(): void {
    try {
      global.persistentStorageSystem.store.remove(REFRESH_TOKEN_KEY)
    } catch (e) {}
    this.idToken = ""
    this._uid = ""
    this.tokenExpiresAt = 0
  }

  // ── Internals ─────────────────────────────────────────────────────────────
  private baseUrl(): string {
    return "https://firestore.googleapis.com/v1/projects/" + (this.config as FirebaseConfig).projectId + "/databases/(default)/documents"
  }

  private docUrl(path: string): string {
    return this.baseUrl() + "/" + path
  }

  private async request(method: string, url: string, body?: object): Promise<Response> {
    await this.ensureSignedIn()
    try {
      const init: any = {method, headers: {Authorization: "Bearer " + this.idToken}}
      if (body) {
        init.headers["Content-Type"] = "application/json"
        init.body = JSON.stringify(body)
      }
      return await this.internet.fetch(url, init)
    } catch (e) {
      throw new CloudError("offline", "" + e)
    }
  }

  private async httpError(res: Response): Promise<CloudError> {
    let text = ""
    try {
      text = await res.text()
    } catch (e) {}
    if (res.status === 403) return new CloudError("denied", "HTTP 403")
    if (res.status === 409 || text.indexOf("ALREADY_EXISTS") >= 0) return new CloudError("conflict", "HTTP " + res.status)
    return new CloudError("failed", "HTTP " + res.status)
  }

  /** Refresh the stored identity, or create a new anonymous user if there is none. */
  private async signIn(config: FirebaseConfig): Promise<void> {
    const store = global.persistentStorageSystem.store
    const saved = store.has(REFRESH_TOKEN_KEY) ? store.getString(REFRESH_TOKEN_KEY) : ""
    if (saved) {
      const res = await this.fetchOrOffline("https://securetoken.googleapis.com/v1/token?key=" + config.apiKey, {
        method: "POST",
        headers: {"Content-Type": "application/x-www-form-urlencoded"},
        body: "grant_type=refresh_token&refresh_token=" + encodeURIComponent(saved),
      })
      if (res.status === 200) {
        const j = await res.json()
        this.adopt(j.id_token, j.refresh_token, j.user_id, j.expires_in)
        return
      }
      // A rejected refresh token (revoked, or another project): start a new identity.
      store.remove(REFRESH_TOKEN_KEY)
    }
    const res = await this.fetchOrOffline("https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=" + config.apiKey, {
      method: "POST",
      headers: {"Content-Type": "application/json"},
      body: JSON.stringify({returnSecureToken: true}),
    })
    if (res.status !== 200) throw new CloudError("denied", "Sign-in refused (HTTP " + res.status + ")")
    const j = await res.json()
    this.adopt(j.idToken, j.refreshToken, j.localId, j.expiresIn)
  }

  private adopt(idToken: string, refreshToken: string, uid: string, expiresIn: string): void {
    this.idToken = idToken
    this._uid = uid
    this.tokenExpiresAt = getTime() + (parseInt(expiresIn, 10) || 3600)
    global.persistentStorageSystem.store.putString(REFRESH_TOKEN_KEY, refreshToken)
  }

  private async fetchOrOffline(url: string, init: any): Promise<Response> {
    try {
      return await this.internet.fetch(url, init)
    } catch (e) {
      throw new CloudError("offline", "" + e)
    }
  }
}
