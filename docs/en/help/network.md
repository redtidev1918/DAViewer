---
title: Networking and proxy
description: Where to set the proxy, what address format to use, how the connection test works, and what to do when the sign-in page won't load.
---

# Networking and proxy

**Language / 语言:** [中文](/help/network.md) · English

## Proxy settings {#where-do-i-set-the-proxy}

Open **Settings → Proxy**. There is a single field: **HTTP proxy address**.

## Address format {#what-do-i-type}

The format is `host:port`, for example:

```
127.0.0.1:7890
http://127.0.0.1:7890
```

Notes:

- **The port is not fixed**: use the **HTTP or Mixed port** shown by your proxy app (Clash and similar tools display it on the main screen or in settings).
- **`127.0.0.1` means "the proxy runs on this device"**: use it when the proxy app and DAViewer are on the same phone or PC. To let a phone use a proxy running on your PC, enter the PC's LAN IP (e.g. `192.168.x.x`) and enable "allow LAN connections" in the proxy app.
- Only **HTTP proxies** are supported (most tools' HTTP/Mixed ports qualify). No SOCKS, and no usernames/passwords in the address.

## Connection test and auto-detection {#the-three-buttons}

- **Save and test**: saves the address and checks connectivity to DeviantArt.
- **Test DeviantArt connection**: tests the current settings without changing anything.
- **Restore auto-detect**: clears the manual proxy and returns to auto-detection (system proxy and environment variables); it re-probes immediately.

The test requests DeviantArt’s `/robots.txt` using the current configuration. A successful result confirms that request only. It does not verify image hosts, downloads, or the in-app sign-in page. The app does not change your system browser’s proxy configuration.

## Startup connectivity status {#what-does-the-startup-message-mean}

On launch you may briefly see "Checking DeviantArt connectivity…":

- Direct or proxied connection available: the startup connectivity check passed.
- Unreachable → set a proxy as above or check your network; details are in **Settings → Diagnostics**.

## Sign-in page loading failure {#the-sign-in-page-won-t-load-is-blank-stuck}

1. Make sure the proxy app is running and the port is right; tap "Test DeviantArt connection".
2. Blank or stuck page: tap **refresh in the top-right corner** of the sign-in page.
3. A notice mentioning "Max challenge attempts exceeded" indicates the sign-in page did not complete the challenge. Follow DeviantArt’s instructions and avoid repeated refreshes.
4. macOS 12/13 special case: the in-app test may pass while the sign-in page still needs the **system proxy** (System Settings → Network → Proxies).

## Reporting a network problem

**Settings → Diagnostics** shows runtime logs and can export up to 20 launches. DAViewer redacts detected sensitive fields; review the export before including it in a GitHub report.

## Technical details

For WebView2, WKWebsiteDataStore, and environment-variable precedence, see [Networking and proxy internals](/en/networking.md).
