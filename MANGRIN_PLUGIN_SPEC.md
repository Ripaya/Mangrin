# Mangrin plugin system: design guide

Date: 2027-01-02

## How to use this document

This is reference material, not a task list. Nothing here is an instruction to start, create, move, change or run anything. Act only on what the owner asks, and use this document to do that correctly. If a request conflicts with it, point that out and ask.

## 1. Goal

Add a plugin system to Mangrin, an existing Flutter manga, manhwa and webtoon reader. Plugins can add sources, features, components and styles anywhere in the app, limited by the permissions granted to them.

## 2. Fixed decisions (do not change without asking)

- Flutter app, licensed AGPL-3.0.
- Targets: Android, Linux, Windows, macOS. No App Store release.
- Serverless, with no database.
- Plugins are JavaScript only. No native code in plugins.
  - **Sole official-only exception — Mihon compatibility:** A signed, downloadable Kotlin/Java add-on runs Mihon/Aniyomi extensions (Android APK/DEX; Linux/Windows/macOS JAR on JVM), paired with an official JavaScript plugin for repositories, settings, and UI. Built by GitHub Actions from public source, verified by SHA-256 hash and the owner's Ed25519 signature before loading, and gated behind a clear full-access warning to users. No community plugin may use or load it, and this exception does not permit any other native code in plugins.
- A new native ability is added to the app core and shipped in an app update.
- Three repositories:

| Repository | Holds |
| --- | --- |
| `mangrin` | Main app, plugin permission system and rules |
| `mangrin-plugins` | All official plugins, including ones taken from other projects, and the signed official index |
| `mangrin-community` | Community manager plugin, community index, submission template |

  Local sibling folders in Termux use lowercase names (`mangrin-plugins`, `mangrin-community`); GitHub repositories use proper capitalization.

## 3. Existing code

- The app already works in parts. Inspect it before proposing changes, and keep what works.
- It already has a plugin screen that does something else. Its role is redefined in section 10.
- **Mihon compatibility** (official-only exception):
  - **Existing built-in support (`DartotsuExtensionBridge`) stays untouched** exactly as it is, as a preloaded plugin. Do not modify, move, extract, replace, or remove it or its code until separately instructed.
  - **Separate official store Mihon plugin (written independently):**
    - Paired **official JavaScript plugin** (repositories, settings, UI) + our own **Kotlin/Java runtime add-on** (Android DEX/APK; Linux/Windows/macOS JAR on JVM).
    - Written **without copying any `DartotsuExtensionBridge` or other UPL-licensed code**. Where reuse is needed, use only Apache-2.0 Aniyomi or Mihon sources, keeping their copyright notices and licence.
    - Old built-in support and new store plugin must work **side by side without conflicting** (separate plugin IDs, method channels, storage directories, and class loaders).
    - No community plugin may use, invoke, or load the add-on. This exception does not allow any other native code in plugins.
  - **Required verification and safety checks (enforced in core under AGPL-3.0):**
    - Load the add-on **only** when the official plugin's Ed25519 signature, the add-on's SHA-256 hash, AND the add-on's Ed25519 signature all verify — **never** by plugin ID alone.
    - Copy the add-on into app-private storage **readable only by the app** (`owner-only`, non-writable, non-executable).
    - Pin a SHA-256 hash for every Java runtime download per platform (fail closed if missing or mismatched).
    - Use **immutable versioned release tags** (never `latest` or branch names).
    - Build the add-on with **GitHub Actions from public source**.
    - **Never** put the owner's private signing key in any repository or in GitHub Actions.
    - Show a clear **full-access warning** to users before installing/enabling, explaining that extensions bypass the JS permission system.
    - **Safe mode** skips loading the add-on entirely.
- **Mahomi** has been largely restored, needs a few fixes and will be online soon. It is maintained under a separate account of the owner.
  - It stays pre-installed and preconfigured, with `bundle.json` configured from Drive as before.
  - Decouple it from the core so it behaves as a preloaded plugin. Do not remove or relocate it.
  - Whether it appears in the official plugin store is undecided.
- Shurimi is dismissed.

## 4. Core architecture

- The core owns native abilities: files, downloads, notifications, video (if added), signature checks, permission prompts.
- Each plugin runs in its own JavaScript runtime with memory and time limits.
- Only functions for granted permissions are registered in that runtime. There is no other route to the network or files.
- `Extendable(id: ...)` slots mark the places where plugins add or change UI. The core draws all plugin UI.
- The plugin API is versioned from the first release.
- Safe mode starts the app with all plugins off.
- Protected areas that no plugin can change, hide or cover: permission prompts, the basic plugin list, safe mode, signature checks, permission enforcement.

## 5. Permissions

Any plugin may request these. The user approves them on install.

| Permission | Allows |
| --- | --- |
| `ui.button`, `ui.popup` | Buttons, menu items, popups |
| `ui.component` | Cards, sections, interactive parts |
| `ui.screen`, `ui.settings` | New screens and settings pages |
| `ui.modify` | Hiding, moving or replacing parts |
| `theme`, `style`, `layout` | Colours, fonts, spacing, arrangement |
| `reader.read` | Knowing the open chapter and page |
| `reader.control` | Turning pages, changing reading mode |
| `reader.overlay` | Layers over pages |
| `reader.image` | Processing page images |
| `library.read`, `library.write` | Reading or changing the library |
| `history.read`, `history.write` | Reading or changing history and progress |
| `source.fetch`, `catalog.fetch` | Chapters and pages; browsing and search |
| `network` | Requests to declared domains only, including after redirects |
| `storage` | The plugin's own data |
| `file.import`, `file.export` | Files the user picks |
| `clipboard.write`, `share`, `link.open` | Copying, sharing, opening links |
| `notify` | Notifications |
| `background`, `download` | Scheduled work, offline downloads |
| `plugin.connect` | Using features another plugin offers, never its permissions |

Official plugins only:

| Permission | Allows |
| --- | --- |
| `ui.override` | Replacing screens or navigation |
| `core.extend` | Changing built-in features; the manifest lists exactly which |
| `content.register` | New media types such as anime |
| `network.any` | Requests to any domain |
| `data.backup` | Exporting or restoring app data |
| `plugin.manage` | Installing, updating, removing plugins, with user confirmation |
| `update.urgent` | Flagging a fix as urgent, without forcing it |

Running logic needs no permission of its own. Permissions cover what the logic touches.

## 6. Trust and updates

- Official status comes only from a valid signature on the exact version, never from the repository or a manifest field.
- The community manager can never grant official status or official permissions.
- The app verifies the file hash for every download, and the signature for official plugins.
- The private signing key is created and held by the owner. It never enters a repository.
- An update that asks for new permissions needs new approval. A new version does not inherit a signature.
- The core can disable a broken version through the signed index. Plugins never force updates.

## 7. Plugin package

`manifest.json` (ID, name, description, author, version, plugin API version, minimum app version, permissions, network domains, category, tags, licence, source link), `main.js`, `README.md`, `LICENSE`, `CHANGELOG.md`, icon, assets. Settings and data are stored outside the package.

## 8. Repository layout for plugins

The owner works in Termux. The three repositories are **sibling folders**. Never create `mangrin-plugins` or `mangrin-community` inside the app folder.

```
<parent folder>/
  mangrin/            app repository
  mangrin-plugins/    official plugins
  mangrin-community/  community store and index
```

Find the app repository root first, and use its parent folder. If that parent cannot be written to, ask for a location.

```
mangrin-plugins/
  plugins/<plugin-id>/
  shared/
  scripts/build-index
  index.json
```

- Each plugin has its own version, changelog and licence.
- A script generates `index.json` from the manifests.
- Release tags look like `mahomi-v1.2.0`. The app downloads only that plugin's zip.
- Build and test only changed plugins. A change in `shared/` rebuilds every plugin that uses it.
- Outside projects come in with `git subtree add` without `--squash`.

## 9. Install and run flow

1. Fetch the index and show the list.
2. Fetch README and changelog when a plugin is opened.
3. Show permissions in plain words, then download on approval.
4. Verify hash, and signature for official plugins.
5. Start the runtime with approved functions only.
6. The app calls the plugin on events; the plugin calls approved functions.

## 10. Nested plugin structure

```
Plugins screen (native, with search)
  1. GitHub integration plugin
  2. Official plugin store plugin
       official plugins
       Community plugin store plugin
             community plugins
```

- The native screen provides search, a basic list with on/off switches, and safe mode.
- It starts with two plugins: GitHub integration and the official plugin store.
- **GitHub integration:** for anonymous data or report sending. It must be opt-in, show what will be sent before sending, and never embed a GitHub token. The method is undecided, because truly anonymous sending may need a relay server.
- **Official plugin store:** adds Installed and Browse categories, sorting and filtering to the screen.
- **Community plugin store:** installed from inside the official store. Only then do community plugins appear, at the deepest level. It is signed as official, and its code lives in `mangrin-community`.
- Each store adds UI that makes navigation easier. Users must always know whether they are seeing official or community plugins.
- UI design and placement are left to the AI agent, following the app's existing style.
- Every plugin shows its badge, permissions, licence and source link. Hashes, signatures, contact details and review notes are never shown.

## 11. Submissions and licences

- Submission fields: plugin layout, plugin format, contact method, team members, extra notes, repository link, licence.
- Name, version and permissions are read from the manifest.
- Contact details stay out of public issues and pull requests.
- Plugins must be AGPL-3.0 compatible (for example MIT, Apache-2.0, GPL-3.0, AGPL-3.0). GPL-2.0-only is not.
- Projects taken from elsewhere keep their copyright notices, licence, credits and history, and changes are marked. No licence means written permission is needed first.
- A translation into another language keeps the original licence.

## 12. Candidate libraries (check current docs and platform support first)

| Job | Library |
| --- | --- |
| JavaScript runtime | `flutter_qjs_next` |
| Network | Keep `http` (HTTPS) and also adopt `dio` |
| Zip | `archive` |
| Paths | `path_provider` |
| File hash | `crypto` |
| Signature verification (Ed25519) | `cryptography` |
| HTML parsing | `html` |
| Plugin-defined UI, later | `rfw` |
| Video, later | `media_kit` |

Confirm the JavaScript runtime works on all four targets before building on it. Reject zip entries that write outside the plugin folder.

## 13. Open decisions

- Whether Mahomi is listed in the official plugin store (Mahomi stays pre-installed and decoupled from the main repo).
- How anonymous sending works in the GitHub integration (deferred — not being worked on yet).
- Signing public key and desktop Temurin 21 JRE SHA-256 pins are now configured in core; private signing key remains strictly offline with the owner (`~/.keys/mangrin-ed25519.pkcs8.b64`).

## 14. Quality standard for requested work

- `flutter analyze` and tests pass.
- Each permission has a test for both granted and denied.
- A crashing or looping plugin does not crash or freeze the app.
- Anything not tested on a target platform is reported as untested.
