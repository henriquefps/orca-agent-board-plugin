# Bot apps

A bot can keep a small app on its owner's phone: a screen it declares and data it keeps, where the owner decides by tapping
instead of chatting, or a [page of the bot's own design](#a-page-as-the-whole-app) as the whole app. The phone draws it ([`phone.md`](phone.md#the-bots)); what the owner decides goes to the bot's Home Chat.

| Light | Dark | 320 px, in Portuguese | An item | Decided | An editable list |
|---|---|---|---|---|---|
| ![](screenshots/phone-bot-app-light.png) | ![](screenshots/phone-bot-app-dark.png) | ![](screenshots/phone-bot-app-320-pt.png) | ![](screenshots/phone-bot-app-detail-light.png) | ![](screenshots/phone-bot-app-decided-320-pt.png) | ![](screenshots/phone-bot-app-rules-light.png) |

| Earlier screens | An item touched in a Custom block | An earlier screen without a place for an item | On the home screen |
|---|---|---|---|
| ![](screenshots/phone-bot-app-screens-dark.png) | ![](screenshots/phone-bot-app-asked-320-pt.png) | ![](screenshots/phone-bot-app-others-320-pt.png) | ![](screenshots/android-pin-light.png) |

| The bot's computer is away |
|---|
| ![](screenshots/phone-bot-app-away-320-pt.png) |

| A page as the whole app | The change it tells of, whole | Both lines, at 320 px | Another of its screens |
|---|---|---|---|
| ![](screenshots/phone-page-app-dark.png) | ![](screenshots/phone-page-app-change-320-pt.png) | ![](screenshots/phone-page-app-lines-320-pt.png) | ![](screenshots/phone-page-app-books-dark.png) |

| A sheet of the page | A correction, with Undo | Without a connection | An answer, in its place |
|---|---|---|---|
| ![](screenshots/phone-page-app-book-320-pt.png) | ![](screenshots/phone-page-app-undo-320-pt.png) | ![](screenshots/phone-page-app-offline-320-pt.png) | ![](screenshots/phone-page-app-decided-320-pt.png) |

Demo data (`agent-board-engine --serve <port> --demo`): Flat Scout, whose flats are invented; Plant Sitter, whose computer is away; and Shelf Keeper, whose app is a page over a few hundred invented books (the skill's
[`example-page/`](../skills/bot-app/example-page/), which needs Python 3).

## Using it

- **Open it** from the Bots tab: a tap on a bot with an app opens the app; the bubble at the top opens its Home Chat. A bot
  without an app opens its chat.
- **Need you** has the bot while its app has items to decide ("4 flats to decide"), and the tab's badge counts it.
- **Decide** with an item's buttons, on its card or in its detail. The card becomes one line with **Undo**; a decision may ask why,
  with ready reasons or your own words under **Other**. A reason is optional.
- **When the bot gets it:** two minutes after your last tap, or at once with **Tell it now**. The computer counts, so closing the
  phone does not stop it. The countdown waits while an item's detail or an editable list is open, five minutes at most each
  time. Until then everything can be undone. Without an answer from Orca it waits, and still can be undone.
- **After it went out** the item moves to where your decision takes it, marked **Sent to** the bot, until the bot deals with it.
- **An editable list** (such as the rules the bot learned) is changed by you with the pencil, the bin and **Add**. Each change
  is a decision like the others. The bot never makes a rule of a reason by itself: it asks in a message, and you answer.
- **Notifications:** Settings › Notifications › **Bot apps** (on) is for all of them on this phone; the app's ⋯ menu mutes one app, on every
  phone. A tap opens the app at the item the bot named.
- **The bot changed the screen:** the app says **I changed the screen** once, with the bot's reason, and two buttons: **Go back to how it was** or **OK**. A question of
  the bot waits until you answer that.
- **Earlier screens** (⋯): the last 10, with when each came, the one in use marked and **Use this one** on the others. It changes only the screen, at once; items,
  decisions and rules stay. The bot hears of it with your next decisions (**Undo** until then), and its next change starts from the screen you chose.
  An earlier screen shows every item of today: one it has no filter for is under **Others**, or with what waits for you when it does.
- **A block of the bot's own** (a chart, a map) may be among the others. A touch on an item there opens that item with its buttons; you decide there, and land on its line with **Undo**.
- **Pin to home screen** (⋯, in the Android app): an icon with the bot's picture and name that opens its app in a window of its own, one per bot, beside the main one:
  each stays where it was left, and Recents has a card for each, with the bot's name and picture (on a Samsung phone, the picture once the app was [built with it](../android/README.md#the-bots-icons)). The icon returns to the open window as it is. Back (or the arrow) at the app's first screen
  leaves for the home screen. The app's notifications open in that window too. When the bot has no app any more the window has its
  chat, or the Bots tab when the bot is gone. A bot opened from the Bots tab stays in the main window. The row is not in a browser, nor in an Android app from before it.
- **Bots of every computer** the board reads over OrcaLink have their app there, Windows included. A computer that is only read through the CLI (not paired in Settings › Connection) gives none.
- **The bot's computer is off or away** for more than a minute: the app says so and shows the last it had. You decide as always; the bot gets it, once, when its computer is back.

### A page as the whole app

For what is looked around in more than cleared: the bot draws its own screens, search and corrections below a slim bar of the app.

- **The bar** always has the way back, the page's title, the chat and ⋯; the page may add two buttons. When the page breaks, a line says so with **Try again**, and the arrow leaves the app.
- **Things to decide** stay beside it, as described above: while something waits, a line under the bar says so and a tap opens the list; back is the page as you left it. A page with a place of its own for them has no such line, and shows there what you decided, until the bot deals with it. ⋯ › **Things to decide** always has them, and Need you counts them as in any app.
- **The bot changed the screen:** one line under the bar, until you answer; a tap opens the whole text with its two buttons. It and the line above take 88 px at most, together.
- **A link** of the page (a post, an ad) opens in the browser, as in any app.
- **Back** closes the page's sheet or goes to its previous screen before it leaves the app. The X of a sheet that a link opened goes to the first screen. A notification or a link can open one of its screens.
- **Corrections take effect at once**, by a program of the bot's and without its model, with **Undo** for eight seconds where there is a way back. ⋯ › **What this app does directly** lists all it can do so. Sending, paying, publishing and deleting for good are never among them.
- **Without a connection** the last version opens with the data it had, and says from when. A search or a correction says that it needs the computer.
- **It remembers** small things on this phone, such as the last visit. Settings › Clear saved data removes that and the kept version.
- **A bot of another computer** has its page and its data here; what needs its program says that it is not available.

## For a bot

The skill [`bot-app`](../skills/bot-app/SKILL.md) teaches a bot to build its app and keep it: copy the folder into the bot's `skills/`, once. From then on the engine that serves the phone keeps it at its own version. The format of its files, the check to run before
publishing and what comes back are in the skill's [`format.md`](../skills/bot-app/format.md), the only description of them, with a whole app in [`example/`](../skills/bot-app/example/).

The engine looks at the folder each second, on another computer [as below](#a-bot-of-another-computer), and runs the same check as `--check-app`. While the files have errors the phone keeps the last version
that passed, also after a restart of the engine. A version that stays broken for 10 seconds with no chat of the bot at work is told to
its Home Chat, once.

## Where it differs from A2UI

- The screen and the data are two files read whole, not a stream of messages: `screen.json` is one `createSurface` without `dataModel`, and `data.json` is
  that data model.
- `screen.json` has two keys of ours beside `createSurface`: `change`, the bot's words for the owner, and `basedOn`, the screen it started from.
- The components are ours; none of the Basic Catalog's. No functions but `openUrl` and `openChat`, no `@checks`, `@accessibility`, `@metadata` or other catalogs.
- A list's template is per filter, and it reads `/items` only. `states` shows a block by the item's state.
- `Page` is a page of the bot's own as `root`, with the requests it may make and the command that answers them.
- A `Message` or an `EditableList` binds an object or a list with a fixed shape.
- An event is delivered later and together with others, can be undone until then, and carries the owner's reason. Edits of a list are events, not
  two-way bindings.
- Errors are lines of text for the bot, not `error` messages.

## How it works

- **Engine** (`BotAppFormat.swift`: the folder and the check; `BotHome.swift`: a bot's home on this or another computer, and the skill; `BotApps.swift`: the rest; for a page of the bot's own `BotAppPage.swift`: the page as its frame gets it, `BotAppRequests.swift` and `BotProgram.swift`: its requests). The bots are those in the board's last
  read; on this computer a bot's folder is opened once per look and its files by name under it, without following links.
- **Kept** in `bot-apps/` of the config folder (0600), per bot: the last version that passed with its pages, the last 10 screens with theirs, which one the owner chose, the decisions waiting, the messages on their way,
  the delivered ones the bot has not dealt with, the notification ids already sent, and the mute; for a bot of another computer also its name, picture and Home Chat.
- **Neither lost nor twice.** A tap is saved before the phone hears it worked. When the countdown ends and the Home Chat answers, the decisions become one
  message, saved with an operation id before it is sent. Without a clear answer (Orca away, an engine restart in the middle) the
  same message goes again under the same id to the same chat, and Orca takes it once. A refusal means it was not taken: it
  goes again as a new one, to the Home Chat of that moment. A busy chat queues it.
- **A screen's version** is a hash of its blocks and its Custom pages; the bot's words are not in it. The same screen again is the same version, moved to the top.
- **Going back** leaves the bot's files alone. The engine draws the kept screen over the bot's `data.json`, writes that screen into `app/chosen/` with a new `basedOn`, and
  puts a decision (`use_earlier`, or `use_latest` for the bot's own again) among those waiting. From then on it takes from the bot new data, and a new screen only with that `basedOn`; another one is an error the bot is told of,
  and `--check-app` says the same for a folder beside `app/`. So a bot that edits its own old file can't bring back by accident what the owner left. A taken screen ends it, and `app/chosen/` goes.
- **An earlier screen over today's data** (`BotApp.on`): states without a filter join its `decide` filter when the bot's own screen has them under one, else a filter "Others"; a Message or an editable
  list whose data has another shape is left out; a card that finds none of its words shows the item's title.
- **The whole app as a page** is [below](#how-a-page-as-the-whole-app-works).
- **A Custom page** (`BotAppPage.swift`, `GET /chat/app?bot=&page=&dark=`, with the checks of the chat's routes) runs in `<iframe sandbox="allow-scripts">`, with `sandbox` in its own policy too:
  - *No way out.* An opaque origin, so no board, no storage, no other bot. `default-src 'none'`: images and fonts only as `data:`. Its scripts run by their hash, so nothing it makes up at run time does, and
    the engine puts a line at the start of each that takes WebRTC away, which no policy closes; a frame it opens can run only those same scripts. The app's own `frame-src 'self'` stops it from navigating itself elsewhere, the sandbox
    from navigating the app or opening windows. Name lookups the browser may do ahead for a link are asked off (`X-DNS-Prefetch-Control`); no test here can show that they are.
  - *Its data* goes in as a message, an object of what the screen binds, never written into the page: it can't become markup unless the page itself makes it so, and then no script in it runs.
  - *It can't decide.* The only thing it can say is "show this item". The app listens only after a touch in the page (the frame has the focus and the touch is recent), once for each, and opens its own sheet: the item's detail, or its title and
    the card's words, and the buttons of the Actions the screen names. Those are out of the page's reach and take no tap in the first half second. So a page that asks by itself gets nothing, one that asks for another item shows that item's name, and a decision is one tap of the owner's on a button of the app,
    pending and undoable as any.
  - *It can break.* One that throws, or says nothing for 8 seconds, is a line with **Try again**. The page's name is kept while it loads, so one that froze the whole app (Android's WebView runs it in the same process) is not loaded the next time without a tap.
- **WebSocket** (the page's own, the same access as the chat's): `app.open {bot}` is followed by `app` lines, the whole app each time something in it
  changes: `name`, `avatar`, `screen`, `data`, `decisions` (each with its `stage`: `pending`, `sending`, `sent`), `left` (ms), `held`, `late`, `muted`, `working`,
  `open` (the notification's), `parts` (name and hash), `typed` (the addresses its page sent in actions), `direct` (its program can run here), `screens` (the kept ones: `id`, `at`, `title`, `used`), `change` (until answered: `back`, `title`, `why`) and `home`; `gone` when it has none. `app.decide {bot, component, event, target, text}`, `app.undo {bot, decision}`, `app.send`,
  `app.hold {bot, on}`, `app.mute {bot, on}`, `app.use {bot, screen}`, `app.keep {bot}` (the change was seen), `app.close`. While the engine has not read the bots yet (it just started) each is refused with `not_ready`, and the page asks again. The engine takes only what the screen declares for an item that is there, in its state.
- **Addresses:** `#app=<bot>`, `#app=<bot>/<item>` and `#app=<bot>?<screen of its page>`. A notification's id is `app:<bot>`, so both kinds of phone open `#chat=app:<bot>`, which the page takes to
  the app at what the notification opens. A pinned icon opens `#app=<bot>` (`Chat.pin`, `OrcaShell.pin`; `status().pins` says the app and the launcher can),
  in the bot's window ([how](phone.md#the-android-app-1)).
- **The page** (`web/botapp.js`) draws everything the bot wrote as text, but a Custom page, and checks a link again before it makes one.
- **Logs** have counts and codes only.

### How a page as the whole app works

- **The same isolation** as a Custom page: the opaque origin, the policy, its scripts by their hash, no WebRTC. The app (`web/botpage.js`) takes its messages as a stranger's: a screen's name, a title, two buttons, 4 KB to remember, the name of a part, a request, an address. The app draws its own bar, lines, sheets and toasts outside the frame.
- **The frame** is made once per version of the screen, below the bar, and stays while the list is over it. New data and parts are sent into it. The app sends the page Inter's bytes, as nothing loads there, and the theme each time it changes.
- **Steps back** are the app's: each `orca.go` after a touch is an entry of its history (`#app=<bot>?<screen>`), 20 at most; without a touch it replaces the current one. So a page can't fill the way back.
- **A page that froze the app:** the app's mark that a page runs (`baLoading`) goes when the phone leaves the app. One still there at the next start means the page never let go, and it waits for a tap.
- **What was decided** goes in with the data (`orca.decided`): for each item with a decision its label, `done`, the reason and whether it can be undone, from the same `app` line the list is drawn from, so also from the kept one. The page can't change it.
- **Parts** (`app/parts/*.json`): the `app` line has each one's name and hash. `GET /chat/app?bot=&part=<name>` gives one whole, with its hash in `X-Part`. The phone reads again those the page used when their hash changed, and hands them over with the new data in one step.
- **Never half read.** An app with a `Page` is read once two looks a second apart find the same files, and only if they are still the same after; on another computer the [rule below](#a-bot-of-another-computer) says the same. A version that does not pass the check changes nothing. A part that did not change is not read again.
  The last good version is kept with its parts, each under its hash and written before the version that names them.
- **Requests** (`app.request {bot, name, params, run, again}`, `app.unrequest {bot, run}`): the engine takes only what the screen in use declares, with parameters that fit the declaration, and runs the declared command:
  - *How it runs:* no shell; the bot's home as its folder; a process group of its own; only stdin and stdout (stderr goes nowhere), none of the engine's open files; the environment of a login (`HOME`, `USER`, `LOGNAME`, `SHELL`, `PATH`, and `LANG`, `LC_ALL`, `TZ`, `TMPDIR` when set), built anew and never copied, as the engine's holds keys.
  - *How it ends:* at its time (10 seconds, or what the declaration says up to 30) or past its size (256 KB, 16 KB for an action) the group gets SIGTERM and a second later SIGKILL. What a program left running is killed when it ends.
  - *How many:* two queries and one action at a time for each bot, eight waiting, 120 queries and 20 actions a minute.
  - *What it is not:* a sandbox. The program is the bot's own and can do what the bot can on that computer, which includes reading what the same user may read.
- **An action needs a touch:** the frame has the focus and the touch is seconds old (`navigator.userActivation`), checked by the app, where the page can't reach. The app can't know what was touched, so a page can use a touch for any action it declares: that is why they are declared, listed in the menu, recorded and limited to what can come back.
- **An address** (`orca.open`) opens from a touch, one for each, and only when it is, whole, a text of what the page was given: the bound data or a part it asked for, as the app has them, so also without a connection. The page picks among the bot's addresses and can't put what it knows into one.
  What it sends in an action may end in the data by the bot's program, so the engine keeps the addresses in there that the bot had not written (`typed` in the `app` line, the last 200), and the app opens none of them. What is left: which of the bot's addresses was opened says something, and a program that builds an address out of other words is the bot's own.
- **Once.** The phone numbers each action. When the answer is lost it asks again under the same number, and the engine answers with what came of it; after a restart of the engine it says that it does not know.
- **Written down:** `app/actions.jsonl`, by the engine, whatever came of it; an action that can't be written there is not done. **Undo** runs the action the answer named, from the engine's memory, never from the page. The declarations with `tell` reach the Home Chat in one message two minutes after the last action.
- **Without a connection:** the phone keeps the ten apps of this kind opened last (IndexedDB `agent-board-apps`: the last `app` line, the parts used, the page and its policy). Their frame loads from the service worker (`/chat/app?…&kept=1`), under the engine's own policy, whose `sandbox` keeps the origin opaque.
  The frame's own `sandbox` allows an origin only then, because a frame without one never asks the service worker.

### A bot of another computer

- **The calls** are Orca's own, over the pairing the board already has: `files.readDir`, `files.stat` and `files.readChunk` to read; `files.write`, `files.writeBase64Chunk` and `files.delete` to
  write, which carry `expectedExecutionHostId: "local"` as Orca's clients do (the workspace is that computer's own; Orca refuses the write when it is not). The engine reaches the names in the
  bot's home, and what is under `app/`, `app-draft…/` and `skills/bot-app/`.
- **Links.** Orca follows a link in a bot's folder, also out of it. The engine reads only what the folder's list says is a plain file in plain folders, and checks the list and the file's stamp again before it uses what it read.
- **When it looks:** every 5 seconds while a phone has the app open or the bot works (and 15 seconds after); every 5 minutes otherwise. A bot without an app: one list of its home, every 15 seconds while it works, else every 10 minutes.
- **What a look costs:** two lists (three with parts), and the size and times of each file. A file is read when these changed, and only that one.
- **Never a mix.** A version counts when two looks, 2 seconds apart, find the same names, sizes and times. An `app/` that is gone counts the same way; a file that is locked, or a home that is not there, says nothing.
- **Away** is a pairing that is down or does not answer. What the engine has stays, also after a restart and after the board dropped that computer's rows (30 minutes); the row in Bots comes back from
  what is kept. It goes when the computer answers without that bot. Messages go out once the board has read the computer again.
- **What is written there** (`decisions.jsonl`, `app/chosen/`) is written before the message that speaks of it. A computer that went away in the middle keeps the message waiting, and what was written is not
  written twice. A locked file is tried four times, 15 seconds apart; then the message, which has all of it, goes without.
- **A draft** (on every computer): a file `check` in `app-draft…/` is answered with `result.txt`, by the function behind `--check-app`, and removed.
- **The skill** (on every computer): at the engine's start and every 6 hours, `skills/bot-app/` of each bot that has it gets the files of this version (`skills/bot-app` beside the web app's
  folder). Other files there stay. The last line of its `SKILL.md` says the version, so an older engine never takes a newer one's back. A folder that is a link, or a skill of that name that is not ours, is left alone.
