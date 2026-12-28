# Bot apps

A bot can keep a small app on its owner's phone: a screen it declares and data it keeps, where the owner decides by tapping
instead of chatting. The phone draws it ([`phone.md`](phone.md#the-bots)); what the owner decides goes to the bot's Home Chat.

| Light | Dark | 320 px, in Portuguese | An item | Decided | An editable list |
|---|---|---|---|---|---|
| ![](screenshots/phone-bot-app-light.png) | ![](screenshots/phone-bot-app-dark.png) | ![](screenshots/phone-bot-app-320-pt.png) | ![](screenshots/phone-bot-app-detail-light.png) | ![](screenshots/phone-bot-app-decided-320-pt.png) | ![](screenshots/phone-bot-app-rules-light.png) |

| Earlier screens | An item touched in a Custom block | An earlier screen without a place for an item | On the home screen |
|---|---|---|---|
| ![](screenshots/phone-bot-app-screens-dark.png) | ![](screenshots/phone-bot-app-asked-320-pt.png) | ![](screenshots/phone-bot-app-others-320-pt.png) | ![](screenshots/android-pin-light.png) |

Demo data (`agent-board-engine --serve <port> --demo`): Flat Scout, whose flats are invented.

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
- **Pin to home screen** (⋯, in the Android app): an icon with the bot's picture and name that opens its app. When the bot has no app any more it opens its
  chat, or the Bots tab when the bot is gone. The row is not in a browser, nor in an Android app from before it.
- **Only bots of the computer that serves the phone** have their app there.

## For a bot

The skill [`bot-app`](../skills/bot-app/SKILL.md) teaches a bot to build its app and keep it: copy the folder into the bot's `skills/`. The format of its files, the check to run before
publishing and what comes back are in the skill's [`format.md`](../skills/bot-app/format.md), the only description of them, with a whole app in [`example/`](../skills/bot-app/example/).

The engine looks at the folder each second and runs the same check as `--check-app`. While the files have errors the phone keeps the last version
that passed, also after a restart of the engine. A version that stays broken for 10 seconds with no chat of the bot at work is told to
its Home Chat, once.

## Where it differs from A2UI

- The screen and the data are two files read whole, not a stream of messages: `screen.json` is one `createSurface` without `dataModel`, and `data.json` is
  that data model.
- `screen.json` has two keys of ours beside `createSurface`: `change`, the bot's words for the owner, and `basedOn`, the screen it started from.
- The components are ours; none of the Basic Catalog's. No functions but `openUrl` and `openChat`, no `@checks`, `@accessibility`, `@metadata` or other catalogs.
- A list's template is per filter, and it reads `/items` only. `states` shows a block by the item's state.
- A `Message` or an `EditableList` binds an object or a list with a fixed shape.
- An event is delivered later and together with others, can be undone until then, and carries the owner's reason. Edits of a list are events, not
  two-way bindings.
- Errors are lines of text for the bot, not `error` messages.

## How it works

- **Engine** (`BotAppFormat.swift`: the folder and the check; `BotApps.swift`: the rest). The bots are those of this computer in the board's last
  read; a bot's folder is opened once per look and its files by name under it, without following links.
- **Kept** in `bot-apps/` of the config folder (0600), per bot: the last version that passed with its pages, the last 10 screens with theirs, which one the owner chose, the decisions waiting, the messages on their way,
  the delivered ones the bot has not dealt with, the notification ids already sent, and the mute.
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
  `open` (the notification's), `screens` (the kept ones: `id`, `at`, `title`, `used`), `change` (until answered: `back`, `title`, `why`) and `home`; `gone` when it has none. `app.decide {bot, component, event, target, text}`, `app.undo {bot, decision}`, `app.send`,
  `app.hold {bot, on}`, `app.mute {bot, on}`, `app.use {bot, screen}`, `app.keep {bot}` (the change was seen), `app.close`. The engine takes only what the screen declares for an item that is there, in its state.
- **Addresses:** `#app=<bot>` and `#app=<bot>/<item>`. A notification's id is `app:<bot>`, so both kinds of phone open `#chat=app:<bot>`, which the page takes to
  the app at what the notification opens. A pinned icon opens `#app=<bot>` (`Chat.pin`, `OrcaShell.pin`; `status().pins` says the app and the launcher can).
- **The page** (`web/botapp.js`) draws everything the bot wrote as text, but a Custom page, and checks a link again before it makes one.
- **Logs** have counts and codes only.
