---
title: Networking and proxy
description: Proxy implementation mechanics in DAViewer — priority chain, platform coverage, and maintainer checks (setup steps live in the Help Center).
---

# Networking and proxy

**Language / 语言:** [中文](/networking.md) · English

Sign-in and web session verification share the embedded WebView's network settings.

- **App proxy** covers OAuth token exchange, API calls, media, downloads,
  embedded sign-in, web-session verification and hidden website adapters.
  Platform coverage is listed below.
- **System browser** uses its own network configuration for external links
  such as open-on-web actions and mature-content preferences.

The app can configure its own route but cannot silently reconfigure an external
browser. UI and diagnostics must describe this boundary instead of promising
that one successful test covers both routes.

Where to set the proxy, the address format, and everyday scenarios are covered in the Help Center's [Networking and proxy](help/network.md); this page describes the implementation mechanics and maintainer checks.

## Selection and persistence

The App runtime priority is:

1. a persisted in-app manual proxy;
2. the OS system proxy (`scutil` on macOS, registry on Windows);
3. `https_proxy`, `http_proxy`, or `all_proxy` (lowercase and uppercase);
4. `DAKIT_PROXY_URL` supplied at build time;
5. direct connection.

The settings screen accepts an HTTP CONNECT proxy as `host:port` or a full URL
such as `http://127.0.0.1:7890` (replace 7890 with the HTTP/Mixed listener
port displayed by the proxy app). The in-app setting rejects SOCKS, HTTPS-to-proxy, and
URLs containing proxy credentials.

`export all_proxy="http://127.0.0.1:7890"` works when launching from that shell.
Finder, Start Menu, and most desktop launchers do not inherit the variable, so
release users should prefer the persisted App setting for App traffic and a
system proxy or VPN for external browsers. On macOS 12/13, the sign-in WebView
also relies on the system proxy.

Clearing the manual setting immediately re-runs automatic detection. The
connectivity test sends a bounded DeviantArt request through the effective App
route. It reports App reachability only; detailed socket errors remain in
Diagnostics.

## Platform coverage

| Platform | App API / media / downloads | Hidden public browser adapter | Sign-in WebView |
| --- | --- | --- | --- |
| Android | system/VPN or dynamic App proxy | process-wide WebView override | same process-wide WebView override |
| Windows | dynamic App proxy | shared WebView2 environment | same WebView2 environment |
| macOS 14+ | dynamic App proxy | `WKWebsiteDataStore.proxyConfigurations` | same `WKWebsiteDataStore.proxyConfigurations` |
| macOS 12/13 | dynamic App proxy | OS system proxy only | OS system proxy only |
| Linux | not a current build target (no `linux/` platform directory; CI builds Android/macOS/Windows only) | — | — |

On Windows, embedded sign-in, authorization popups, hidden WebViews and cookie
access share one WebView2 environment. WebView2 follows Windows proxy settings.
Only manual, environment variable and build-time overrides add `--proxy-server`.
Embedded pages wait for the environment and offer Refresh on failure. Controllers
sharing the data directory need consistent options and scheme registrations.

## Startup connectivity status

While restoring the session, the splash screen reports proxy detection and performs a bounded App-side DeviantArt connectivity
check:

- with no proxy detected, it says that a direct connection is being tried;
- when direct access fails, it tells the user to enable a proxy/VPN;
- with a proxy, it shows the address and distinguishes reachable from
  unreachable;
- proxy changes trigger a new check.

This copy describes App traffic only; it never claims an external browser uses
the same route.

## Sign-in recovery flow

DAViewer opens the DeviantArt authorization page and then the home page in
the same embedded WebView to verify the same account's web session. Settings,
proxy tests and diagnostics remain available before sign-in. See the
[sign-in contract](authentication.md#one-entry-sign-in-contract) for the
authorization deadline and session verification rules.

The Windows ZIP build registers the protocol under `HKCU\Software\Classes\dakit`.
If Windows launches a second process for `dakit://oauth/callback`, it forwards
the callback to the original window, where `app_links` delivers it to DAKit.

Providers may return HTTP 403, 429 or 503 with an interactive security check.
Users complete the check in the app. Those status codes alone cannot establish
a network failure or sign-out. The connectivity test only checks the app's
HTTP route. If the embedded page fails to open, check WebView coverage above,
including the system proxy on macOS 12/13.

## Maintainer checks

Before a network or authentication release:

1. verify direct, automatic, manual, environment, and clearing behavior;
2. test `all_proxy=http://127.0.0.1:<port>` with working and stopped proxies;
3. verify App connectivity copy does not claim to test an external browser;
4. test embedded sign-in, return to the original window, cancellation,
   close/reopen, refresh after expiry, duplicate, late and cold-start callbacks.
5. verify the sign-in page can display provider checks without reporting a
   false network failure.
6. check token exchange, same-account web session verification and personalized
   recommendations separately. Users with valid authorization must be able to
   verify a missing web session in the app. Public content must never replace
   personalized recommendations.
7. verify hidden public adapters can refresh anonymously and degrade without a
   login prompt;
8. on Windows, verify protocol registration, process forwarding, and a moved
   release folder;
9. keep raw proxy, HTTP, parsing, and package details in Diagnostics only.
