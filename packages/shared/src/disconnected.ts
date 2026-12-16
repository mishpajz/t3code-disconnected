// Feature gates for the t3code-disconnected fork (DISCONNECTED.md). Constants, so no runtime
// setting can turn calling home back on. Each is ANDed into upstream's own switch at the
// subsystem's entry point, so the gate always wins and upstream code stays in place.
import { DISCONNECTED } from "@t3tools/contracts/disconnected";

/** T3 Connect: cloud relay, account linking, managed endpoints, cloudflared and Clerk sign-in. */
export const T3_CONNECT_ENABLED = !DISCONNECTED;

/** Tailscale integration: running the `tailscale` command and Tailscale Serve. */
export const TAILSCALE_ENABLED = !DISCONNECTED;

/** Product analytics sent to T3's PostHog ingest endpoint. */
export const ANALYTICS_ENABLED = !DISCONNECTED;

/** Desktop auto-update checks and downloads from the release feed. */
export const DESKTOP_AUTO_UPDATE_ENABLED = !DISCONNECTED;

/** Looking up `t3` releases with `npm view` or the public npm registry. */
export const NPM_RELEASE_CHECK_ENABLED = !DISCONNECTED;

/** CLI self-update and runtime downloads from npm/GitHub (`t3 update`, npm launcher, SSH bootstrap). */
export const RUNTIME_DOWNLOADS_ENABLED = !DISCONNECTED;

/** Fetching LiteLLM model pricing from GitHub; bundled rates are used instead. */
export const REMOTE_PRICING_ENABLED = !DISCONNECTED;

/** ACP registry index, package downloads and CDN icons; local ACP commands still work. */
export const ACP_REGISTRY_ENABLED = !DISCONNECTED;

/** Bitbucket Cloud integration; it checks sign-in against api.bitbucket.org even with no token. */
export const BITBUCKET_ENABLED = !DISCONNECTED;

/** Theme marketplace backed by open-vsx.org. */
export const THEME_MARKETPLACE_ENABLED = !DISCONNECTED;

/** Copying links to T3's hosted app (app.t3.codes): prompt links and hosted pairing links. */
export const PROMPT_LINKS_ENABLED = !DISCONNECTED;

/** Triage cloning upstream's source when a draft opens, and its agent fetching a newer playbook. */
export const TRIAGE_UPSTREAM_FETCH_ENABLED = !DISCONNECTED;

/** Asking for a GitHub star on upstream's repo, which first checks the user's stars on api.github.com. */
export const GITHUB_STAR_PROMPT_ENABLED = !DISCONNECTED;

/** Background services connect to 169.254.169.254 to tell whether they run on a cloud VM. */
export const CLOUD_METADATA_PROBE_ENABLED = !DISCONNECTED;

/** T3 wordmark in the app UI; the fork shows no product logo there. */
export const T3_WORDMARK_ENABLED = !DISCONNECTED;

/**
 * Packaged desktop builds use their own app ID, install folder and profile folder. With
 * upstream's, Windows and package managers see the fork as upstream T3 Code, upstream's
 * installer or updater replaces it, and a running upstream app holds its single-instance lock.
 */
export const DESKTOP_OWN_APP_IDENTITY = DISCONNECTED;

export const DISCONNECTED_DESKTOP_APP_ID = "com.t3tools.t3code.disconnected";
export const DISCONNECTED_DESKTOP_PRODUCT_NAME = "T3 Code Disconnected";
/** Install folder name (from the packaged app's package.json) and profile folder name. */
export const DISCONNECTED_DESKTOP_PACKAGE_NAME = "t3code-disconnected";
