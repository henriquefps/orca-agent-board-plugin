# Orca Agents for Android

The phone app ([docs/phone.md](../docs/phone.md)) in a native shell: the pages come from your computer, as in the
browser, and the app adds what a web app can't do: notifications you can answer, sharing from any app into a chat, and
its own updates. What it does and
how it works: [docs/phone.md, "The Android app"](../docs/phone.md#the-android-app).

Kotlin and [Capacitor](https://capacitorjs.com) 9 from Maven Central; there is no Node project here. Android 12 or newer.

## Build

Needs a JDK 21 and the Android SDK (`ANDROID_HOME`, or `sdk.dir` in `android/local.properties`).

```sh
android/scripts/build.sh          # signed: android/dist/orca-agents.apk and app.json; without a key, a debug build
android/scripts/build.sh debug    # a debug build in any case
linux/install.sh                  # (on a Mac mac/install-server.sh) puts android/dist where the computer offers it to phones
```

It runs the unit tests and lint first. Without any credential it still builds and runs: a debug build, with
notifications off and a line in Settings saying why.

Phones are asked to update when a commit touched `android/` or a bot's icon changed since the last build: the version is then
one more than the last one built or offered here (`app.json`), or the number of commits that touched `android/` when that is higher. A rebuild where
neither changed keeps the version. Build releases from `main`.

## The bots' icons

Samsung's Recents draws only an icon that is in the APK. So the signed build asks the engine that serves the phone on this computer for
the bots of its board, on every computer, and puts each one's picture or mascot in the app (`scripts/icons.mjs`; it needs Node 22). After
a new bot or a new picture, on the computer that serves the phone:

```sh
android/scripts/build.sh && linux/install.sh    # on a Mac: android/scripts/build.sh && mac/install-server.sh
```

The phones then offer the update. Until it is installed, and for a bot whose picture is an emoji or its letter, everything works
and only Samsung's Recents shows the app's own icon.

- Run it with your computers on: a bot the board does not show gets no icon. With the engine stopped the build stops too, or the
  update would take away the icons the phones have.
- The pictures stay in `android/icons/`, which git ignores, and in the APK. With no engine set up on the computer (CI, a new
  clone) the app builds without them. The APK has them, so give it only to your own phones.
- A debug build has them only when `AGENT_BOARD_PORT` and `AGENT_BOARD_OWNER` name an engine; for the one below, `8450` and `me@example.com`.

## Credentials

Never in the repository. The script reads them from the environment, or from the group `orca-agents` of
[skv](https://github.com/henriquefps/skv), a local vault, when the computer has it:

| Name | What | Used by |
|---|---|---|
| `ANDROID_KEYSTORE` (file), `ANDROID_KEYSTORE_PASSWORD` | the PKCS12 store with the signing key, alias `orca-agents`; one password for both | the build |
| `GOOGLE_SERVICES_JSON` (file) | the Firebase project's config for the Android app | the build |
| `FCM_SERVICE_ACCOUNT` (file) | the Firebase service account that sends | the engine, once |

**The signing key is for ever:** Android installs an update only when the same key signed it. Keep a copy.

```sh
keytool -genkeypair -storetype PKCS12 -keystore orca-agents.p12 -alias orca-agents -keyalg RSA -keysize 4096 \
        -validity 36500 -dname "CN=Orca Agents"
```

## Your own Firebase project

Notifications travel through Firebase Cloud Messaging, encrypted by your computer for your phone.

1. In the [Firebase console](https://console.firebase.google.com) create a project (no Analytics) and add an Android app
   with the package name `dev.hfps.orcaagents`. Download its `google-services.json`: `GOOGLE_SERVICES_JSON` is its path.
2. Project settings › Service accounts › Generate new private key. A service account of its own with only the role
   *Firebase Cloud Messaging API Admin* is better than the default one.
3. Give the key to the engine, once, on the computer that serves the phone app. It goes to the Secret Service (on a Mac the
   Keychain), not to a file. On Linux:

   ```sh
   ~/.local/libexec/agent-board/agent-board-engine --fcm-account < service-account.json
   # or: skv run orca-agents -- sh -c '~/.local/libexec/agent-board/agent-board-engine --fcm-account < "$FCM_SERVICE_ACCOUNT"'
   systemctl --user restart agent-board-serve
   ```

   On a Mac:

   ```sh
   "$HOME/Library/Application Support/agent-board/server/bin/agent-board-engine" --fcm-account < service-account.json
   launchctl kickstart -k gui/$(id -u)/dev.hfps.agent-board.serve
   ```

4. Build and install the app, then Settings › Notifications › **Notifications on this phone**.

## Install on the phone

Tailscale on and signed in, open `https://<computer>.<tailnet>.ts.net:<port>/android/orca-agents.apk` in the phone's
browser and open the download. Later versions are offered inside the app.

Android asks once to allow installs from the browser, and once from the app. Play Protect may not know the app and offer
to send it to Google for a scan; **More details › Install without scanning** skips that.

## On the emulator

`scripts/demo.mjs` runs a debug build against a `--demo` engine (invented data): it stands in for `tailscale serve` and,
without credentials, for Firebase, handing the engine's real encrypted messages to the app over adb.

```sh
(cd engine && swift build)
android/scripts/build.sh debug && adb install -r android/app/build/outputs/apk/debug/app-debug.apk
node android/scripts/demo.mjs                 # then type http://localhost:8450 in the app
```

With several emulators, `ANDROID_SERIAL` picks one and `--port` another set of ports. Its header says how to make a demo chat ask something, work, or everything rest. The status bar's chip needs an image of
Android 16 QPR1 (`android-36.1`) or newer. With the credentials in the environment, `--firebase` sends
through the real service, on an emulator whose image has Google Play services:

```sh
skv run orca-agents -- node android/scripts/demo.mjs --firebase
```

`http://localhost` and the stand-in for Firebase exist only in debug builds.
