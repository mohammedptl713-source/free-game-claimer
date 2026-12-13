# Privacy Policy — LootDrop

**Effective Date:** December 13, 2026

LootDrop is a local-first Android application designed to help users discover free PC game promotions and manage their personal game backlog.

## 1. Data We Collect
**LootDrop does not collect, sell, or transmit analytics, telemetry, advertising IDs, or personal tracking data to the developer.**

All app data — including your claimed game history, bookmarks, watchlist items, backlog ratings, collections, PC hardware profile, and preferences — is stored **locally on your device** in an on-device SQLite database.

## 2. Optional Third-Party Integrations
LootDrop only communicates with external services to fetch public game information or when you explicitly enable an optional feature:
- **Public Store & Deal APIs** (Epic Games Store, Steam Store/Web API, GamerPower, CheapShark, Open Exchange Rates): Used solely to display public game listings, reviews, specs, exchange rates, and prices.
- **Optional GitHub Gist Cloud Sync**: If you sign in with a personal GitHub token (`gist` scope), your Vault backup JSON is saved exclusively to a **private Gist** in your own GitHub account. Your token is stored only on your device.
- **Optional Discord Webhook**: If you paste a Discord Webhook URL in Settings, LootDrop posts selected game alerts only to that webhook URL.
- **Optional Steam Public Library Sync**: If you enter a public Steam Vanity ID or SteamID64, LootDrop reads your public Steam game list to mark games you already own.
- **In-App Browser**: When you open a store page (Steam, Epic Games, GOG, Google Calendar, or YouTube), your session and cookies are handled directly by Android WebView with those websites under their respective privacy policies. LootDrop never reads or extracts your store passwords.

## 3. Data Deletion
You can clear your local cache at any time from **Settings → Reset Local Cache**, delete your private Cloud Sync Gist directly from GitHub, or uninstall the app to remove all local data.

## 4. Contact
For privacy questions or support, please open an issue on the [LootDrop GitHub repository](https://github.com/mohammedptl713-source/free-game-claimer/issues).
