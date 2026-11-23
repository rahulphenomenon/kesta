/**
 * Firebase config for Send to Kesta (see docs/ARCHITECTURE.md §6).
 *
 * Committed with EMPTY values. Paste the project ID and web API key locally
 * (Firebase console → Project settings → General → Your apps → web app), and
 * never commit them: a local pre-commit hook refuses commits where these are set.
 * While either value is empty, Send to Kesta says it isn't set up.
 *
 * Lens Studio resolves modules when it compiles the Lens, so this file must exist;
 * it can't be git-ignored.
 */
export const KESTA_FIREBASE_CONFIG = {
  projectId: "",
  apiKey: "",
}
