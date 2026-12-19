---
title: Login and account
description: How to sign in, why the app sometimes asks you to sign in again, cookie import/export, and mature-content settings.
---

# Login and account

**Language / 语言:** [中文](/help/login-and-account.md) · English

## How do I sign in?

Tap **Login** in the top-right corner. Sign in and authorize DAViewer on the official DeviantArt page inside the app. Keep the page open and complete any security checks. If Windows asks to open DA Viewer, choose **Open** to return to the original window.

You have five minutes to authorize the app once the login screen opens. If the request expires, tap **Refresh** in the top-right corner to start a new one.

After authorization, DAViewer opens the DeviantArt home page in the same window to check the web session needed for personalized recommendations. If prompted, tap **Verify session** and use the same account you just authorized. You can stay signed in to the app.

### What if Google sign-in returns 403?

If you signed up with Google, keep choosing Google on the DeviantArt page. Google sign-in can still return 403. Complete any checks on the page. If you keep returning to the login form, see [DeviantArt's sign-in help](https://www.deviantartsupport.com/kb/en/article/what-should-i-do-if-i-am-having-trouble-logging-in).

## Why is the feed still empty after signing in?

DAViewer checks app authorization and the web session separately. The DeviantArt home page can return 403 even after authorization succeeds. In that case the web session is still unverified. **For You** never substitutes public content for personalized recommendations.

1. Open **Settings → Login status** and check both **Recommendations & browsing** and **Watching, favourites & notifications**.
2. If only the web session needs verification, follow the prompts in the app using the same account. If the page won't open, check [Networking and proxy](network.md).
3. Once verification finishes, return to **For You** and pull down to refresh.

## What do the "session expired" notices mean?

Two kinds, with different fixes:

- **Web session expired; recommendations and other web features are limited** → tap **Sign in again** on the notice, or re-login from Settings.
- **App authorization expired** → tap **Re-authorize** and go through sign-in once more.

Neither affects content you've favourited or downloaded.

## Sign out / switch accounts

- Sign out: **Settings → Logout** (also signs out the in-app website session).
- Switch accounts: **log out first, then sign in** with the new account. Cookie import refuses mixed accounts.

## View, export, and import cookies

A cookie is the website's "login ticket" — DAViewer uses it to act as you on DeviantArt's web features. Entry point: **Settings → Account cookies**:

- **View/copy**: shows the current cookies as JSON; "Copy cookies (JSON)" copies them to the clipboard so you can back them up.
- **Import**: tap "Import cookies". Three formats are accepted — JSON exported by this app, cookie arrays from browser extensions, or raw `name=value; name=value` header text.
- If you're signed in, imported cookies must belong to the **same account**. DAViewer rejects anonymous cookies and mismatched accounts. You can dismiss the authorization prompt after import. Official API features still require in-app authorization.

## Mature content

DAViewer doesn't have its own mature-content switch; it follows your DeviantArt account preferences: **Settings → DeviantArt account settings → Mature content settings** (opens the matching page on deviantart.com). Change it there, then refresh the app.

## Technical details

The full authentication and session-recovery mechanics (error policy, recovery transaction, cold-start contract) live in [Authentication and session recovery](/en/authentication.md) — you don't need it for everyday use.
