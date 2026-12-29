# Extensions

Dyno can run extensions written in a format that other launchers use from a folder on your Mac. It uses its own compatibility layer, written for Dyno from the public API names. **It is not fully compatible.** Many published extensions will not run, because they need Node.js, a sign-in, or parts of the API listed as missing below.

Dyno is not connected with the makers of other launchers, and there is no store: you choose a folder yourself.

## Adding one

1. Launcher settings → Extensions: turn extensions on.
2. Choose a folder that contains `package.json` and **built** JavaScript, one `<command>.js` per command, at the top level, in `dist` or in `build`. TypeScript sources have to be bundled first.
3. Read the trust question and decide.

The agreement covers the exact code in the folder. If any `.js`, `.cjs` or `.json` file changes, the extension stops running until you agree again. Symbolic links, `node_modules` and `src` are left out.

[Examples/Extensions/reading-list](../Examples/Extensions/reading-list) is a complete example with a list, details, a form, storage and settings.

## What an extension can and cannot do

| Can | Cannot |
|---|---|
| Load http and https addresses (up to 20 MB each) | Read or write files outside its own folder |
| Read and set the clipboard | Run programs, AppleScript or shell commands |
| Paste, and read the selected text (needs Accessibility) | Open files or start programs by path |
| Open links, also in a chosen app | See API keys, snippets, clipboard history or other extensions' data |
| Show a file in Finder | Use Node.js modules other than `path` |
| Store up to 5 MB of its own data | Run in the background |

Each extension runs in its own JavaScript engine, off the main thread. Code that keeps the processor busy for 10 seconds is stopped, and a command without a page is ended after 60 seconds.

## What works

“Tested” means an automated test in this repository runs it. “Written” means the code exists but no test covers it.

| API | State | Notes |
|---|---|---|
| `List`, `List.Item`, `List.Section`, `List.EmptyView`, `List.Dropdown` | Tested | Search, keywords, sections, loading state. Pagination is ignored. |
| `List.Item.Detail` | Written | Markdown and metadata. |
| `Grid`, `Grid.Item`, `Grid.Section` | Tested | `columns` or `itemSize`. Fit, inset and aspect ratio are ignored. |
| `Detail` with `Metadata` | Tested | Markdown basics. Label, link, tag list and separator. |
| `Form` with `TextField`, `TextArea` | Tested | |
| `PasswordField`, `Checkbox`, `Dropdown`, `DatePicker`, `Description`, `Separator` | Written | A date picker always offers date and time. |
| `Form.TagPicker`, `Form.FilePicker` | Missing | |
| `ActionPanel`, `Action`, `Action.Push`, `Action.SubmitForm` | Tested | |
| `ActionPanel.Section`, `ActionPanel.Submenu` | Written | A submenu's actions appear in the same list, with its name in front. |
| `Action.CopyToClipboard`, `Paste`, `Open`, `OpenInBrowser`, `ShowInFinder` | Written | |
| `Action.OpenWith`, `Trash`, `CreateSnippet`, `CreateQuicklink`, `ToggleQuickLook`, `PickDate` | Missing | |
| `useNavigation`, `popToRoot`, `closeMainWindow` | `popToRoot` tested, others written | |
| `LocalStorage`, `Cache` | Tested | |
| `showToast`, `Toast` | Tested | Shown as one line in the launcher. Toast actions are ignored. |
| `showHUD`, `confirmAlert`, `open`, `showInFinder` | Written | |
| `Clipboard.copy`, `paste`, `read`, `readText`, `clear` | Written | Text only. |
| `getPreferenceValues`, `openExtensionPreferences` | Values tested | Text, password, checkbox and dropdown settings. Passwords are kept in the Keychain. |
| `getSelectedText`, `getFrontmostApplication`, `getApplications` | Written | |
| `environment` | Written | `supportPath` is empty and `canAccess` is always false. |
| `Icon`, `Color`, `Image` | Partly | Common icon names map to system symbols; the others show a neutral symbol. Images from https addresses and the `assets` folder load. Masks are ignored. |
| `launchCommand`, `AI`, `OAuth`, `MenuBarExtra`, `trash` | Missing | Using one fails with a message that names it. |

**React:** function components only. `useState`, `useReducer`, `useEffect`, `useMemo`, `useCallback`, `useRef`, `useContext`, `useId`, `useSyncExternalStore`, fragments, context, `memo` and `forwardRef`. `useState`, `useEffect`, `useMemo`, `useRef`, `useContext` and fragments are tested. Class components, `lazy`, portals and error boundaries are not supported.

**Utilities** (`@dyno/utils`): `useForm` is tested. `usePromise`, `useCachedPromise`, `useCachedState`, `useFetch`, `useLocalStorage`, `getFavicon` and `showFailureToast` are written. `useExec`, `useSQL`, `runAppleScript` and `OAuthService` are missing.

**Platform:** `fetch`, `Headers`, `Response`, `AbortController`, `URL`, `URLSearchParams`, `TextEncoder`, `TextDecoder` (UTF-8), `atob`, `btoa`, timers, `structuredClone`, `crypto.randomUUID`, `console` (output is discarded) and the `path` module. `fetch` is tested against a local server, for cancelling and for refusing local files. Naming another Node.js module is allowed; using it fails with a message.

**Commands:** `view` and `no-view`, with up to three arguments. `menu-bar` commands and background intervals are left out, and the settings page says so.
