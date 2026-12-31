---
title: FAQ
description: Quick fixes for the most common sign-in, loading, mature-content, and update questions.
---

# FAQ

**Language / 语言:** [中文](/help/faq.md) · English

## The sign-in page won't load or gets stuck

Close and reopen it. If it persists, check the proxy in **Settings → Proxy** and run "Test DeviantArt connection". See [Networking and proxy](network.md).

## The page asks for a CAPTCHA or account confirmation

Follow the instructions on the DeviantArt page and keep the sign-in window open.

## "Recommendations need recovery", but Daily Deviations work

Daily Deviations uses app authorization; **For You** requires a verified web session. If the app is authorized, use the same account to verify the web session. See [Login and account](login-and-account.md).

## Mature content is hidden or blurred

DAViewer follows your DeviantArt account preferences; there is no in-app override. Go to **Settings → DeviantArt account settings → Mature content settings** (opens deviantart.com), make sure "show mature content" is on and age verification is complete, then refresh the app.

## macOS asks for Keychain permission

DAViewer stores sign-in credentials in the macOS keychain. Confirm the prompt names the DAViewer app you downloaded from the official release page before granting access. The preview package does not guarantee the same signing identity across versions.

## Switching accounts {#i-want-to-switch-accounts}

**Log out first, then sign in** with the new account (Settings → Logout). Don't switch accounts via cookie import — it only accepts cookies of the currently signed-in account.

## App updates {#how-do-i-update-the-app}

- When a new version is out, a "New version available" banner appears above the home feed — tap it to read the notes, then "Download" to open the releases page.
- Or check manually: **Settings → Check for updates**.
- Very old versions (Android 0.5.10 and earlier) should download the new package from the releases page and install it over the old one.

## Images load slowly / spin forever

1. Check [Networking and proxy](network.md); configure a proxy if needed.
2. Pull down to refresh the list.
3. **Settings → Clear cache**, then reopen the page (thumbnails re-download; sign-in and favourites are unaffected).

## Removing a content filter {#i-hid-something-by-mistake}

Settings → **Content filters** — tap "Unhide" next to the entry. Items already loaded can reappear unless another rule still hides them. See [Content filters](/en/content-filtering.md).

## Diagnostics and reporting {#still-stuck}

**Settings → Diagnostics**: View logs or export up to 20 launches. DAViewer redacts detected sensitive fields; review the export before including it in a GitHub report.
