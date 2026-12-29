# Dyno Privacy Notice

Document version: 2026-12-30

Publisher and privacy contact: Saryam Engineering Private Limited ("Saryam"), India; support@saryam.com.

Registered address: Industrial Plot No. 11, Area III, Nagavalli Amman Koil Street, Maraimalai Nagar, Chengalpattu, Tamil Nadu 603209, India. GSTIN: 33AAPCS9068L1ZJ.

This notice takes effect on 30 December 2026. It describes the native Dyno app. A future website, payment system, crash-reporting service or cloud feature would require its own accurate disclosure before introduction.

## 1. Local-first design

Dyno has no cloud account, advertising SDK, analytics, telemetry, tracking identifiers, automatic crash uploads or in-app payment collection in this release. Saryam does not receive the contents of your notes, timers, file shelf, media titles, calendar or reminders through a Dyno server. The same is true of your clipboard history, snippets, searches, dictation, recognised text and AI conversations. There is no sale of that app content through the app. Dyno does connect to the independent services described in sections 5 and 6, including any AI service or extension you set up yourself.

## 2. Information kept on your Mac

The app stores settings, chosen weather locations and cached forecasts, named timer deadlines, Pomodoro tasks/history, stopwatch state/laps, notes/checklists, configured launchers and file-shelf records in ~/Library/Application Support/Dyno/state.json. File shelf copies are kept under ~/Library/Application Support/Dyno/Shelf/. Copies are independent of originals. A public release also stores the legal document version and acceptance time locally; this is not uploaded to Saryam.

The launcher keeps more information in the same folder, under Launcher/, Clipboard/ and Extensions/:

- Clipboard history, only after you turn it on: copied text, links, colours, pictures and file paths, with the name of the source app and the time. The normal limits are 200 items, 30 days, 5 MB for each item and 500 MB in total, and you can change them. Dyno skips content that apps mark as concealed or transient, and copies from a list of password managers that you can edit. An app that does not mark a password can still have it recorded, so this history can contain secrets and other people's personal data.
- Snippets, quicklinks, window layouts, AI commands, aliases, favourites and shortcuts that you create.
- How often you use commands and apps, only to order results on this Mac.
- Text recognised in up to 1,000 of the newest pictures in your screenshot folder, only after you turn that search on.
- Exchange rates and the time they were fetched.
- Settings and stored data of extensions, and a record of the extensions and scripts you approved.

API keys and passwords you enter for AI services and extensions are kept in the macOS Keychain, under the name "Dyno AI", not in these files. AI conversations are kept in memory only and are gone when Dyno quits. Dictation sound is not stored.

While the launcher uses the same keyboard shortcut as Spotlight, which it does unless you change it, Dyno keeps a note of the Spotlight shortcuts it has switched off in ~/Library/Application Support/com.Saryam.Dyno.shortcuts/, so that they can be restored.

If you choose a sync folder, Dyno writes a file there with your snippets, quicklinks, window layouts, AI commands and command settings, and reads the files that Dyno on your other Macs wrote there. It does not contain API keys, clipboard history, usage counts or notes. The file is not encrypted. If a cloud service syncs that folder, its provider can process the contents. Files you export contain the same kind of information.

The app also maintains its own weather HTTP cache at ~/Library/Application Support/Dyno/WeatherHTTP/. It stores forecast response bodies, expiry and last-modified metadata, and provider retry/backoff timing. Forecast files are named using a hash of the request URL; this is not encryption. Removing a saved location removes its forecast from the state file but does not delete these separate HTTP cache files.

Except for the Keychain items, the app does not add its own encryption or password protection to this information. macOS permissions, your user account, FileVault if enabled, and your backup configuration determine their protection. Device backups, managed-device software or existing sync tools may copy local data independently of Dyno.

## 3. System media and browser information

While automatic detection is enabled, Dyno reads the Mac's active Now Playing metadata, including title, artist/source, playback status, duration, position and source application identifier. A local bundled helper uses Apple's private MediaRemote framework through the system Perl executable. Dyno requests no artwork, does not record audio, and does not upload this metadata or store it in the state file. Pause detection in Media or quit the app to stop it. The displayed source is rechecked before a playback command.

Optional Safari/Chrome YouTube fallbacks use Apple Events only when connected. They examine matching YouTube tabs for title, channel, URL and playback information, and can send playback commands. Automation permission and a browser JavaScript setting may be required; these capabilities are broader than just reading a title. Dyno does not silently change those browser security settings. This release does not require a Zen browser extension. Old development bridge files, if previously installed, can be removed using the project documentation; that development extension is not used by this release.

## 4. Optional macOS integrations

Calendar access reads upcoming event information and meeting URLs after permission. Optional focus logging writes new completed work sessions to your writable default calendar. Reminders access displays and can complete items after permission. These services may sync through your existing account providers; Dyno cannot control that independent synchronization. Disable optional calendar logging separately to stop future writes; previously written events are not automatically deleted.

Bluetooth access can display connected paired device names. Battery and supported volume/input-mute information are read locally. Global keyboard shortcuts use macOS APIs. The launcher normally opens with Command–Space, which is also Spotlight's shortcut. While Dyno runs, it uses a private macOS function to switch off Spotlight's shortcut, and puts it back when Dyno quits. You can turn this off at the end of the welcome or in Launcher settings. Spotlight itself is not switched off. Fullscreen/display handling uses screen and window geometry, not screen captures or window titles. Notification permission enables Dyno's own timer/focus notifications, not collection of other apps' notifications. Login registration is opt-in. Revoke access in macOS settings or the app's relevant controls.

The launcher can use these further permissions. Each one is optional and is needed only for the features named:

- Accessibility: moving and arranging windows, reading window titles so you can switch between windows, searching the menus of the app in front, reading selected text, pasting, and expanding snippets.
- Typed keys: while snippet expansion is on, Dyno observes key presses in other apps to notice your keywords. It holds no more characters than your longest keyword, in memory only, and does not store or send them.
- Microphone and Speech Recognition: dictation, only while you use it. Recognition runs on your Mac, and Dyno does not offer dictation in languages that would need a server.
- Screen Recording: copying text from an area of the screen that you select. The picture is read on your Mac and then deleted.
- Automation of Finder and System Events: commands such as emptying the Trash.
- Files and folders: files you open or preview, and folders you choose for scripts, sync, screenshots or extensions. File search asks the index that macOS already keeps for file names in your home folder.

## 5. Network requests

### Weather

Searching sends your typed city/place query to Apple's MapKit place-search service. If a selected place has no usable time zone from search or the saved forecast, CLGeocoder sends that place's coordinates to Apple's reverse-geocoding service to resolve its time zone. These are places you choose, not an automatic reading of your device's location; Dyno does not request GPS/location permission for weather. Apple's applicable service terms and privacy policy govern its independent processing: https://www.apple.com/legal/privacy/.

Forecast requests go directly from your Mac to MET Norway's Locationforecast compact API at https://api.met.no/weatherapi/locationforecast/2.0/compact. The queried latitude and longitude are truncated toward zero to four decimal places before being sent. Direct requests also expose your IP address, connection time and ordinary request metadata, including a User-Agent identifying Dyno's version and Saryam's public support contact, to the provider and network infrastructure. This coordinate reduction does not make the requests anonymous. There is no Saryam weather server, weather account or API key, and Saryam does not receive these weather requests through the app.

Automatic weather refresh checks only the selected place while the island is expanded and its saved forecast is over 15 minutes old. Manual refresh and adding/selecting a place also fetch through the HTTP cache. Collapsing the island stops periodic refresh checks; it does not cancel a request already started. The cache honors `Expires`, uses `Last-Modified`/`If-Modified-Since` for conditional revalidation and persists `Retry-After` pauses after HTTP 429/503 responses. A refresh action can therefore reuse locally cached data without another forecast request.

MET Norway is an independent provider with its own terms, privacy information and service logging practices: https://api.met.no/doc/TermsOfService. Its provider logs are stored in Oslo, Norway, outside India. Data license information is at https://api.met.no/doc/License. Dyno does not control this independent processing or delete provider logs. Avoid searching for or saving weather places if you do not want those requests; remove saved locations and quit Dyno to stop future weather activity. Saved forecasts and separate HTTP cache files can remain locally until you clear them. After quitting Dyno, delete WeatherHTTP/ to remove the HTTP cache, or follow section 7 to remove all local app data.

### Exchange rates

When you first convert a currency, Dyno downloads the daily reference rates from the European Central Bank at https://www.ecb.europa.eu/. It asks again, while you use currency conversion, when the saved rates are more than 12 hours old. The request does not contain the amount or the currencies you typed. The bank receives your IP address and ordinary request metadata. See https://www.ecb.europa.eu/ for its privacy information.

### New versions

Once a day, after you accept the terms, Dyno asks GitHub (api.github.com) for the number of the newest public version of Dyno. The request names the app as "Dyno". It does not contain your version, settings or content, or an identifier for you or your Mac. GitHub receives your IP address and ordinary request metadata, may process them outside India, and handles them under its own privacy statement: https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement. Dyno keeps the answer and the time of the request in its settings on your Mac. It downloads nothing by itself: its button opens the releases page in your browser. To stop the daily request, turn off "Tell me about new versions" in Settings → Updates.

### AI services you set up

Dyno has no AI service of its own. AI features stay off until you choose a service (Anthropic, OpenAI, another compatible service, or a model server on your Mac or network) and, where needed, enter your own key. When you ask something, Dyno sends your key, your question, the conversation so far, and any text the command includes, such as selected text or the clipboard, directly to that service. Saryam does not receive it. The service may keep and use this content under your own agreement with it, and may process it outside India. Do not send confidential information, or other people's personal data, unless you are allowed to.

With Anthropic, if the chosen model declines a request, Dyno allows Anthropic to answer with another of its models. Dyno does not show which model answered. A server on your own network may be reached without encryption if its address begins with http.

### Extensions, scripts and web links

Extensions and scripts are programs from other people or yourself. They are off until you turn them on, and each one needs your approval before it first runs and again after its files change. An approved extension can connect to servers its author chose and can send them information, including your clipboard, your selected text and the names of your apps. A script can do whatever your user account can do. Pictures in extensions, and links you open, cause ordinary web requests. Saryam does not review extensions or scripts and does not receive their data.

## 6. Links and support messages

Opening a meeting link, configured URL, Shortcut, external license link or support email hands it to the relevant macOS application/provider. Those providers' policies apply. Support email sent to support@saryam.com discloses the address, content, attachments and other information you choose to send to Saryam and its email service. Saryam uses such messages to handle the request, protect operations and meet legal obligations, not to build advertising profiles. Limit what you send. Ask the privacy contact about access, correction or deletion of support correspondence; retention depends on the support need and applicable legal requirements rather than a promised fixed period.

## 7. Control, retention and deletion

You can edit or remove notes, tasks, timers, locations and shelf copies in the app, clear focus history after confirmation, export focus history as CSV, and back up the Application Support folder. In the launcher and its settings you can delete single clipboard items or the whole history, recognised screenshot text, usage counts, snippets, quicklinks, layouts, AI commands, API keys and extensions.

To remove all local app data:

1. Turn off launch at login, back up anything you need, then quit Dyno.
2. In Finder, delete ~/Library/Application Support/Dyno/ and ~/Library/Application Support/com.Saryam.Dyno.shortcuts/.
3. In Keychain Access, delete the items named "Dyno AI".
4. If you used sync or export, delete the files whose names begin with "Dyno" in the folders you chose.

Removing Dyno.app alone does not delete any of these. Local data remains until removed by you or your system's storage/backup policies. macOS may retain notifications, permissions, logs or backups under its own controls.

Removing the app cannot delete events/reminders already changed in external services or data independently held by a weather, AI, email or other provider, or by an extension's servers. Manage those through that provider. Saryam cannot remotely recover, inspect or erase a Mac's local Dyno files through this release because there is no Dyno cloud account or remote-access feature.

## 8. Rights, children and changes

Applicable privacy rights depend on the information, location and law involved, including applicable Indian law and other mandatory rights where relevant. Contact support@saryam.com for privacy requests or a grievance. We may need proportionate verification to respond, but will not ask you to send passwords or private keys. Local app data can be managed directly on your Mac; requests about independent providers should also be directed to them. Nothing here limits a right to contact a competent authority.

Dyno is not directed at children and has no age-profiling or account-registration system. A child using the app should involve a parent/guardian as required by law. If you believe a support message improperly contains a child's personal information, contact us.

Changes will carry a new document version and be available in Settings → About & legal. Material changes will be disclosed before any new processing, with any consent legally required. Acknowledging this notice is not consent to unrelated future data use or permission to bypass macOS privacy controls.
