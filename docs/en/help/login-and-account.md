---
title: Login and account
description: DeviantArt sign-in, web session verification, session recovery, cookie management, and mature-content settings.
---

# Login and account

**Language / 语言:** [中文](/help/login-and-account.md) · English

## Sign-in procedure {#how-do-i-sign-in}

1. Select **Login** in the top-right corner of DAViewer. Sign in on the DeviantArt page and follow the authorization prompts. If Windows asks to open DA Viewer, choose **Open** to return to the app.
2. If DeviantArt requests a CAPTCHA, follow the instructions on the page.
3. After authorization, DAViewer opens the DeviantArt home page in the same window to check the web session required by For You. If prompted, select **Verify session** and use the account you just authorized. No app logout is required.

Complete authorization within five minutes of opening the sign-in window. If the request expires, select **Refresh** in the top-right corner to start again.

## Empty For You feed after sign-in {#why-is-the-feed-still-empty-after-signing-in}

For You requires separate web session verification. DAViewer does not populate this feed with public artwork while verification is pending. If the DeviantArt home page returns 403 after app authorization, the authorization may be valid while the web session remains unverified.

1. Open **Settings → Login status** and check both **Recommendations & browsing** and **Watching, favourites & notifications**.
2. If only the web session needs verification, follow the prompts in the app using the same account. If the page won't open, check [Networking and proxy](network.md).
3. After verification, **For You** tries to load automatically. If it stays empty, pull down to try again.

### Google sign-in returns 403 {#what-if-google-sign-in-returns-403}

Select Google on the DeviantArt sign-in page. If the page returns 403, follow its verification prompts. If the page repeatedly returns to the sign-in form, see [DeviantArt's sign-in help](https://www.deviantartsupport.com/kb/en/article/what-should-i-do-if-i-am-having-trouble-logging-in).

## Expired sessions {#what-do-the-session-expired-notices-mean}

Use the recovery action shown in the notice:

- **Web session expired; recommendations and other web features are limited** → tap **Sign in again** on the notice, or re-login from Settings.
- **App authorization expired** → tap **Re-authorize** and go through sign-in once more.

An expired session does not delete DeviantArt favourites or downloaded files. The app may be unable to load your favourites until authorization is restored.

## Sign out / switch accounts

- Sign out: **Settings → Logout** (also signs out the in-app website session).
- Switch accounts: **log out first, then sign in** with the new account. Cookie import refuses mixed accounts.

## View, export, and import cookies

DeviantArt uses cookies to identify your account on the website. To view or import them, open **Settings → Account cookies**. Keep these credentials out of public bug reports.

- **View/copy**: shows the current cookies as JSON; "Copy cookies (JSON)" copies them to the clipboard so you can back them up.
- **Import**: tap "Import cookies". Three formats are accepted — JSON exported by this app, cookie arrays from browser extensions, or raw `name=value; name=value` header text.
- If you're signed in, imported cookies must belong to the **same account**. DAViewer rejects anonymous cookies and mismatched accounts. You can dismiss the authorization prompt after import. Official API features still require in-app authorization.

## Mature content

DAViewer doesn't have its own mature-content switch; it follows your DeviantArt account preferences: **Settings → DeviantArt account settings → Mature content settings** (opens the matching page on deviantart.com). Change it there, then refresh the app.

## Technical details

For implementation and recovery rules, see [Authentication and session recovery](/en/authentication.md).
