# Google Cloud setup (done once by the app owner, not by the coding agent)
1. Create a project at console.cloud.google.com. Enable **Google Drive API**.
2. OAuth consent screen: user type **External**; app name "My Workout"; add the scope `https://www.googleapis.com/auth/drive.appdata` (plus `openid` and `email`).
3. **Publish the app ("In production").** If left in "Testing", Google expires refresh tokens after 7 days and the user would be signed out weekly. Apps with only non-sensitive scopes can be published without a review; an "unverified" notice and a 100-user cap may apply, which is fine for personal use.
4. Credentials → Create OAuth client → type **TVs and Limited Input devices** → copy the Client ID and Client secret into **Settings → Google → Add Google credentials** in the app (Google treats this client type's secret as non-confidential). Confirm that `drive.appdata` is on Google's allowed-scopes list for the limited-input flow; if it is not, switch to P9-T4 (iOS client + browser sign-in) and record it in `docs/PLAN_DEVIATIONS.md`.
5. Tap **Save**, then **Sign in with Google** in Settings → Google. Enter the displayed code on Google’s verification page. No rebuild is needed.


The app stores client credentials in the iOS Keychain, with app-protected storage as a fallback for LiveContainer. Client credentials and Google account tokens are excluded from exports and backups. Changing saved credentials signs out the current Google account and disables automatic backup; sign in again and enable automatic backup if desired. Keep the existing LiveContainer data container during an upgrade to retain these settings.

AI Coach uses independently configured provider keys entered inside the app.
