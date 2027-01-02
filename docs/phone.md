# Orca Agents for the phone

The board on an Android phone, as an installed web app (PWA). One computer of yours, Linux or a
Mac, serves it over Tailscale ([setup](#setup-on-the-computer)); it shows every machine that computer's Orca Agents reads. Tapping a card opens its chat in the app
itself (Orca's structured chats) or in Orca mobile (agents in a terminal). Replies, Orca's suggested replies and
closing merged worktrees work from the cards, as on the Mac and Linux apps. Floating tabs at the bottom, up to four: **Agents**,
the board; **Tasks**, what you asked your agents to do; **Bots**, your Orca bots; and **Inbox**, what waits on you across every conversation on main.

| List (light) | Projects (dark) | Inbox (light) | A chat (light) |
|---|---|---|---|
| ![](screenshots/phone-list-light.png) | ![](screenshots/phone-projects-dark.png) | ![](screenshots/phone-inbox-light.png) | ![](screenshots/phone-chat-light.png) |

Demo data (`agent-board-engine --serve <port> --demo`).

Follows Orca mobile up to 0.0.90 (2027-01-02). A daily automation keeps the chat in step with Orca's
releases: [`orca-watch.md`](orca-watch.md).

## Using it

### The tabs and the search

| Agents (light) | (dark) | The search open, over the keyboard | A filtered list |
|---|---|---|---|
| ![](screenshots/phone-bar-light.png) | ![](screenshots/phone-bar-dark.png) | ![](screenshots/phone-bar-open-light.png) | ![](screenshots/phone-bar-filtered-light.png) |

| 320 px, in Portuguese | Four tabs, 320 px | The board's filters (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-bar-320-pt.png) | ![](screenshots/phone-bar-four-320-pt.png) | ![](screenshots/phone-pills-light.png) | ![](screenshots/phone-pills-dark.png) |

- **The tabs** are a pill floating over the bottom of the list. The open one shows its icon and name, the others their icon; a badge
  counts what waits on you there. The pill keeps its place and width whichever tab is open. With one tab there is no pill.
- **The search** is the round button at its right, on Agents, Tasks and Bots. A tap turns the line into the field, over the
  keyboard: **✕** clears the words, **⌄**, the keyboard's search key or a tap on the list closes it. Words left in it keep filtering the
  list: the button is then filled, and a tap returns to them. Each tab has its own words. With no pill the button is alone in the corner.
- Both leave while you scroll down a list and come back when you scroll up, at the top and at the end. In a wide or short
  window (a tablet, a phone on its side) the tabs are a rail on the left, all with their names, and the search stays at the bottom right.
- The open tab is kept on this phone, and each tab comes back where it was scrolled; a tap on the open tab scrolls it to the
  top. A chat, a task and Settings cover the whole screen, without the tabs and the search.

### Install on the phone

1. Install Tailscale on the phone and sign in with the same Tailscale account as the computer.
2. Open the board's address in Chrome: `https://<computer>.<tailnet>.ts.net:<port>` (the address
   `engine/phone-setup.sh` printed).
3. Chrome menu (⋮) › **Install app** (in some versions **Add to Home screen** › **Install**). Orca Agents appears
   among the apps and opens without Chrome's address bar.

Only your own Tailscale login gets in. Anyone else on the tailnet gets "Forbidden".

### Tasks

| Recent (light) | (dark) | Filtered (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-tasks-light.png) | ![](screenshots/phone-tasks-dark.png) | ![](screenshots/phone-tasks-filtered-light.png) | ![](screenshots/phone-tasks-filtered-dark.png) |

| By state (light) | (dark) | By project (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-tasks-state-light.png) | ![](screenshots/phone-tasks-state-dark.png) | ![](screenshots/phone-tasks-project-light.png) | ![](screenshots/phone-tasks-project-dark.png) |

| Picking projects (light) | (dark) | Old tasks (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-tasks-projects-light.png) | ![](screenshots/phone-tasks-projects-dark.png) | ![](screenshots/phone-tasks-old-light.png) | ![](screenshots/phone-tasks-old-dark.png) |

| A task (light) | (dark) | Merge (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-task-light.png) | ![](screenshots/phone-task-dark.png) | ![](screenshots/phone-tasks-merge-light.png) | ![](screenshots/phone-tasks-merge-dark.png) |

| Dropped, its filter on (light) | (dark) | A dropped task (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-tasks-dropped-light.png) | ![](screenshots/phone-tasks-dropped-dark.png) | ![](screenshots/phone-task-dropped-light.png) | ![](screenshots/phone-task-dropped-dark.png) |

| The states (light) | (dark) |
|---|---|
| ![](screenshots/phone-task-states-light.png) | ![](screenshots/phone-task-states-dark.png) |

| 320 px, in Portuguese: the filter | A dropped task | The states | Old tasks |
|---|---|---|---|
| ![](screenshots/phone-tasks-dropped-320-pt.png) | ![](screenshots/phone-task-dropped-320-pt.png) | ![](screenshots/phone-task-states-320-pt.png) | ![](screenshots/phone-tasks-old-320-pt.png) |

| Commenting (light) | (dark) | What became of it (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-task-comment-field-light.png) | ![](screenshots/phone-task-comment-field-dark.png) | ![](screenshots/phone-task-comment-outcomes-light.png) | ![](screenshots/phone-task-comment-outcomes-dark.png) |

| The chat is closed (light) | (dark) |
|---|---|
| ![](screenshots/phone-task-comment-closed-light.png) | ![](screenshots/phone-task-comment-closed-dark.png) |

| Resume: the task on the message (light) | (dark) | What it sends | In a new chat |
|---|---|---|---|
| ![](screenshots/phone-task-record-chat-light.png) | ![](screenshots/phone-task-record-chat-dark.png) | ![](screenshots/phone-task-record-whole-light.png) | ![](screenshots/phone-task-record-new-light.png) |

| A task changes | 400 tasks |
|---|---|
| ![](screenshots/phone-tasks-live-light.png) | ![](screenshots/phone-tasks-long-recent.png) |

What you asked your agents to do, across every chat you type in, one row per task however many chats it lives in. The
computer keeps the list ([tasks.md](tasks.md)); it is off until you turn it on in Settings › Tasks, and the tab comes and goes
with that switch on every open phone. Its badge counts the tasks that ask you something.

- **Three views**, the last change first in all of them, which a line above the rows says:
  - **Recent**, the one a phone opens on until you pick another: one flat list. A task moves to the top when it changes: a
    message about it sent to one of its chats, a turn that says something of it, a fact of its pull request, an answer owed to it, your correction
    ([what changes a task](tasks.md#who-has-the-ball)). A chat that starts or stops moves no other task.
  - **By state:** a section each for Waiting on you, In progress, To do, Parked, Done and Dropped. Waiting on you has the tasks that ask
    you something, then those that **stopped, your move**: work left, nothing asked, nobody on it
    (In progress shows while an agent works on a message about the task: [who has the ball](tasks.md#who-has-the-ball)). A tap on a heading folds it; To do, Parked, Done and Dropped start folded.
    Tasks with no change for 3 days fold under a line that counts them ("12 older").
  - **By project:** a group per project, the one you last acted in first, with its tasks by state in the header. A tap on the
    header folds it.
- **Live:** a task that changes slides to its new place, outlined for a moment, with the state it had next to the one it has.
  Nothing moves under a finger or while the list scrolls. Scrolled down, the rows you are reading stay where they are and a
  button ("2 changed") goes to the top.
- **A row:** the task, what is expected of you or where it stands, its steps ("2 of 5 steps"), its state in words, the project,
  in how many chats it lives, its last three pull requests with their state, how long ago it changed, and "Quiet for 7 days"
  when nobody mentioned it for 5 days or more.
- **Filters**, the same for the three views: **Projects** picks one or more; each state is a button that hides or shows it, with
  how many tasks it has under the other filters. Done and Dropped start hidden, and show the last 7 days. With a filter on, the page
  says how many tasks show ("Filtered: 11 of 21 tasks") next to **Clear filters**.
- **Older tasks, one at a time:** **Go through them**, on the "older" line, shows each with where it stands, its last words and
  when, and five buttons: **Still matters** (it counts as changed now), **Park**, **Done**, **Drop** (it will not be done) and **Not a task**. The next one comes
  at once, **Undo** takes the last answer back, and you can stop at any point. **Open the task** goes to its page and Back returns.
- **Header:** the profile picker (the board's: a task is in a profile when one of its chats is), and
  Settings.
- **Search** reads every word, in the title, the project, what is expected and the status; it also finds done and dropped tasks,
  hidden or older than 7 days.
- The phone remembers the view, the filters and what is folded.

**A task's page** (`#task=<id>`; Back returns to the list, or to the page from a chat opened there):

- **Its state:** a tap on the pill picks another; **Mark done** is one tap. **Dropped** is for what will not be done: the page
  then shows why, where it says where a task stands, and the steps as they were. Next to it the project; under it what is
  expected of you and where it stands.
- **Resume in the chat** (while it is not done or dropped) opens a chat of the task that is on the board: the one other chat at work on it, else
  the one that last moved it, else the one it was asked in. With none there is no Resume. From a task opened in a chat (its Tasks sheet, a card on a message), it returns to
  that chat instead. The task goes [on the message](#the-chat) as a card, beside what the draft already held, and once; the field stays
  yours. Nothing is sent by itself.
- **A comment field** stays at the bottom, whatever the task's state. What you write there is about this task: it corrects the list
  as your word, and when the list can't answer it, the computer asks the chat for you ([how](tasks.md#comments)). It shows in the
  history with its outcome right under it: what changed, "Asked “chat”" with the question, or that nothing changed and why. While
  the chat's answer is on its way the task shows In progress; the answer enters the history. **Retry** is there when the comment
  was not read or not sent. When the task's chats are closed, **New chat in this project with the task's context** opens one with
  the same card, whose record also has the chats the task had (on a machine connected over OrcaLink). Words not sent yet stay in the field until the page reloads.
- **Steps**, each with its proof; a tap marks or unmarks one.
- **Chats:** each one's part (asked here, works on it, was asked about it), its machine, how it is doing now (working, waiting
  on you, idle) and since when its answer is awaited. A tap opens it, in Orca mobile when it has no chat here. A chat that is
  not on the board is its title alone.
- **Links:** the pull requests and releases, with their state.
- **History**, newest first: the words or the fact that changed something, whose, and what changed. A tap opens the chat at
  that message, loading older pages up to it; a line with no message, as a comment, does not open.
- **⋯:** Rename, **Merge with another task** (the suggested duplicate first, with **Keep apart**, then the same project's
  tasks, then the others: the one picked joins this one) and **This is not a task**. Merging and "not a task" can't be undone,
  so they ask first; a state, a step or a name is corrected the same way it was set. A suggested duplicate also shows on the
  page of both tasks.

Corrections show on every phone at once and win over what the engine reads ([tasks.md](tasks.md#the-persons-corrections)). The
last list stays on the phone and reads offline.

### Tasks from a task service

| Recent (light) | (dark) | By state (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-service-tasks-light.png) | ![](screenshots/phone-service-tasks-dark.png) | ![](screenshots/phone-service-state-light.png) | ![](screenshots/phone-service-state-dark.png) |

| By project (light) | (dark) | A task (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-service-project-light.png) | ![](screenshots/phone-service-project-dark.png) | ![](screenshots/phone-service-task-light.png) | ![](screenshots/phone-service-task-dark.png) |

| A comment sent (light) | (dark) | The service away (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-service-comment-light.png) | ![](screenshots/phone-service-comment-dark.png) | ![](screenshots/phone-service-down-light.png) | ![](screenshots/phone-service-down-dark.png) |

| It asks you something (light) | (dark) | No chat of it on the board (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-service-asks-light.png) | ![](screenshots/phone-service-asks-dark.png) | ![](screenshots/phone-service-no-chat-light.png) | ![](screenshots/phone-service-no-chat-dark.png) |

| 320 px, in Portuguese: Recent | A task | A comment sent | The service away |
|---|---|---|---|
| ![](screenshots/phone-service-tasks-320-pt.png) | ![](screenshots/phone-service-task-320-pt.png) | ![](screenshots/phone-service-comment-320-pt.png) | ![](screenshots/phone-service-down-320-pt.png) |

| By state | By project | It asks you something | No chat of it on the board |
|---|---|---|---|
| ![](screenshots/phone-service-state-320-pt.png) | ![](screenshots/phone-service-project-320-pt.png) | ![](screenshots/phone-service-asks-320-pt.png) | ![](screenshots/phone-service-no-chat-320-pt.png) |

When the computer has a task service ([how](tasks.md#from-a-task-service)), the tab shows the tasks your agents keep there. The three views, the
filters, the search, a chat's tasks and tasks on a message work as above. What is different:

- **Nothing is changed by hand:** no state to pick, no Mark done, steps, merge, rename, "not a task" or going through old tasks. To change one,
  comment on it or tell an agent.
- **A row** has the task's number. **Stopped** are the tasks in progress nobody touched for the days the service says, always in sight.
- **A task's page** has the number, the state, what is expected of you or where it stands, its chats on the board, the links, and the history: each
  entry's text, what it did, which agent and on which computer. An entry whose chat is on the board opens it.
- **Resume in the chat** opens the one that last touched the task. With none of its chats on the board, **New chat in this project with the task's
  context** takes its place.
- **A comment** (up to 1,000 characters) is kept in the task's history at the service and goes word for word to that chat, with the task's number. Under it:
  the chat it was sent to, **Retry** when the chat did not take it, or, with no chat of the task on the board, the new chat.
- **When the service can't be reached, or refuses the computer's token,** a line over the tasks says which and since when they are.

### The Bots

| Bots (light) | (dark) | A search | 320 px, in Portuguese |
|---|---|---|---|
| ![](screenshots/phone-bots-tab-light.png) | ![](screenshots/phone-bots-tab-dark.png) | ![](screenshots/phone-bots-search.png) | ![](screenshots/phone-bots-320-pt.png) |

Your Orca bots on every computer, whatever the Agents tab's filters, profile and picked machine are. The tab shows while some
computer has a bot, and its badge counts the bots that need you. The Agents tab keeps its Bots group.

A bot, of any computer the board reads over OrcaLink, may have an **app**, a screen of its own where you decide by tapping, or a whole small app of its own design: [`bot-apps.md`](bot-apps.md). It stays in the list, and opens, while its computer is away.

- **Need you**, first, with its count: each bot with a chat that waits on you (a question, an approval, blocked). A row has the
  bot's picture, its name, the start of what it says there, "+1" when another of its chats waits too, and since when. A tap
  opens that chat; of several, the latest. A bot whose app has something for you to decide is here too ("4 flats to decide"), and a tap
  opens the app.
- **All bots:** every bot in the groups you made in Orca, then the ones in no group; in each, those that need you first, then the
  latest activity. A tap on a group's row folds it, and this phone remembers it. A bot is in the group its own computer has
  it in, else in the one of the only other computer that has it in one. A row has the picture with the bot's state (needs you,
  working, paused; idle has no mark), the start of the last thing it said and when it was last active. A paused bot is muted. A tap opens its
  app when it has one, else its Home Chat (the bot in Orca mobile when it has none); its other chats are behind the chat's chats button.
- With bots on more than one computer, each row names its computer. A computer that is away keeps its bots here, muted, with the
  last they said, as long as the board keeps its cards; they never count as needing you.
- **Search** reads the names, the groups, the computers and what the rows show, and opens folded groups.
- Bots are made, edited, paused and shared in Orca.

### The Inbox

| The Inbox (light) | (dark) | The AI card in the chat (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-inbox-light.png) | ![](screenshots/phone-inbox-dark.png) | ![](screenshots/phone-inbox-card-light.png) | ![](screenshots/phone-inbox-card-dark.png) |

The last tab (design and the engine's side: [inbox.md](inbox.md)). Its badge counts the rows waiting on you. It has no search.

Settings › Inbox turns the Inbox off for every phone and browser of the computer: the tab and the card in the chat
go (and the pill, with Tasks off too and no bot: the board takes the whole screen), and a link or an older notification to the Inbox lands on the board. The rest of this
section is the Inbox on.

| The board with the Inbox and Tasks off (light) | (dark) | Settings › Inbox, off (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-inbox-off-light.png) | ![](screenshots/phone-inbox-off-dark.png) | ![](screenshots/phone-inbox-off-settings-light.png) | ![](screenshots/phone-inbox-off-settings-dark.png) |

- **One row per conversation** on the default branch (main checkouts, the floating workspace and the bots; Settings ›
  Inbox › All branches adds every workspace), holding the conversation's last turn end. With the AI analysis on and a
  plan from the computer, three groups in the plan's order: **Now** (what to do first; a row that waits but came after
  the last plan sits on top, with no reason, until the next one), **Later**, and **No pending ask** (folded by default
  with its count on the heading, a tap opens it; kept per phone): the plan's stale or nothing-to-do rows, then the
  finished and answered ones, newest first. Without AI or without a plan: *Waiting on you* (a decision, a plan, a
  question or an approval, something for you to do yourself, a failed, interrupted or blocked turn: every state but
  finished) and *For your information* (finished and answered), newest first.
- **Header:** the profile picker (the board's: picking one here picks it there too) and Settings; under them the
  chips: Waiting on you · N, Not answered, Decisions, Plans, Finished and Archived, each with its count and shown only
  when it has rows (Decisions and Plans come from the AI analysis, and count only rows not answered yet). A tap filters the list to that chip; another tap
  clears it.
- **A row:** the state (decision, plan, question, action, blocked, finished), the conversation's title, age and **⋯**
  (Open in Orca mobile, Archive); the project and branch. With a brief (the AI analysis's, for the newest turn end):
  what the conversation is for, in one dimmed line; what it needs from you now as the main line (up to 3 lines); a
  small chip with the effort and the minutes ("Quick · 1 min", "Decide · 5 min", "Outside the chat · 10 min"); and
  the plan's reason, dimmed, after a sparkle (read out as "Why"). Without one, the message's first three lines as
  plain text (or the summary an older engine wrote, after a sparkle). When the AI analysis says a plain yes answers
  the turn, **Go ahead** ("Pode
  seguir") sends that to the chat, with a toast. A row a message of yours answered shows an *Answered* pill
  (*Working* while the conversation runs again) instead of its old state, with no Go ahead and its text dimmed, and
  leaves *Waiting on you* by itself: from here, the board, the chat, Orca or Orca mobile. Nothing is marked by hand.
- **A tap on a row** opens the conversation: the phone's chat at that message, else Orca mobile; a conversation whose
  agent is gone opens its whole message in place (Markdown), and a second tap closes it.
- **Archive:** a swipe to the left past a third of the row, or ⋯ › Archive. The row moves under the Archived chip,
  and comes back when the conversation ends another turn (or with ⋯ › Unarchive).
- **The AI card in the chat:** a chat whose Inbox row is not answered yet, while it is not working, ends with a card
  after the agent's last message, opened from the Inbox or from the board: the state pill, the effort chip and the
  age, the whole brief (**About**, **Where it stands**, **Needs from you**, and **Unblocks** when it says something;
  never clamped) and Go ahead when the row offers it; without a brief it is the pill row alone (or an older engine's
  summary). It is no message: it is never copied, quoted or queued, and the transcript stays
  scrolled to the bottom under it. It goes once you answer (Go ahead or any message) or the chat works again, and
  follows the row live.
- **Back from a chat** opened from the Inbox returns there, not to the board.
- **Notifications:** a row entering *Waiting on you* notifies under **Needs you** (see Notifications), its body the
  brief's ask when there is one, else the message; its tap opens
  the chat, or the Inbox tab when the chat does not open on the phone.

### The chat

| Transcript (dark) | Steps open (light) | Prompts and queue (light) |
|---|---|---|
| ![](screenshots/phone-chat-dark.png) | ![](screenshots/phone-chat-steps-light.png) | ![](screenshots/phone-chat-prompts-light.png) |

| Model, effort and mode (light) | Model, effort and mode (dark) | A message under the header (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-chat-effort-light.png) | ![](screenshots/phone-chat-effort-dark.png) | ![](screenshots/phone-toast-light.png) | ![](screenshots/phone-toast-dark.png) |

| Other agents' messages (light) | (dark) | One opened (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-chat-agents-light.png) | ![](screenshots/phone-chat-agents-dark.png) | ![](screenshots/phone-chat-agent-open-light.png) | ![](screenshots/phone-chat-agent-open-dark.png) |

A card of one of Orca's structured chats opens the chat full screen at `#chat=<card id>`. Back (the arrow or
Android's back gesture) returns to the board where it was; with a sheet open, Back closes the sheet first.

- **Header:** the chat's title; its state (waiting for you, finished; not "working", which the steps row says), workspace, branch and machine; the
  workspace's other chats (and **New chat**) behind the chats button; **⋯** with Rename…, Open in Orca mobile,
  Copy Orca session id and New chat. Opening a chat marks its workspace read.
- **Transcript:** your messages on the right, the agent's replies as Markdown (code blocks, lists, links, quotes, and
  tables that scroll sideways in their own box). The newest messages show first; older ones load as you scroll up.
- **A message you send** glides up under the top of the chat, as in Orca mobile, and the reply fills in below it: the
  words stay where they are while you read, also when the turn ends (while the turn has no steps yet, "Working for…"
  shows under the reply). A reply longer than the screen goes on below, with ↓ to go to the latest and follow it. Your own
  scroll always wins, and a permission or a question brings itself into view. A queued message is not pinned.

  | A message just sent (light) | (dark) | Folded notices (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-sent-light.png) | ![](screenshots/phone-chat-sent-dark.png) | ![](screenshots/phone-chat-notices-light.png) | ![](screenshots/phone-chat-notices-dark.png) |
- **Messages from other agents:** what another agent sent the chat through Orca (a worker's report, a question, a
  status, a handoff, a Dispatch's task, an automation's run) is one row, not your bubble: the sender's mark (a bot's
  mascot, emoji or initial, the agent's initial, else a generic agent), the subject or first line as the title, the type
  (done, question, status, handoff, task…) and the sender under it, the time and a chevron. A tap opens the whole
  message below the row as Markdown; another closes it. Several mails delivered together are one row ("+1 message"); opened,
  each says who sent it when they aren't all from one.
- **Steps:** each turn's tool calls, thinking and intermediate replies fold into one row. A finished turn says what it
  did in Orca's words, "2 files edited · 3 commands · 2 files read", its failed calls apart in red ("· 1 failed") and
  then how long it took ("· 31m 1s"); a turn that called no tools says "Worked for 31m 1s · 2 steps", a running one
  "Working for 2m 3s" with a spinner and, on one line under it, what it is at: the command or tool that runs and for how long
  ("Run the new tests 14s"), else "Thinking". A turn you open far into it reads the same, also when it began on an older page. What Claude says to you between its steps shows as a reply while it works, and folds with
  the steps once the turn has its answer, but for the words that lead into a question and the first after a message you steered in. A reply the agent ended before a subagent's answer woke it stays in sight. A tap lists each call: what it was for in the agent's own words when it gave
  them (Claude's commands carry a description: "Run the new tests"), with the command under it, else the tool and
  its command, file or pattern. A command reads by what it runs, as in Orca: without the `cd … &&`, `set` and comment
  lines before it, "…" standing for the lines after. A call that failed shows in red with its error line under it (the last line of its
  output that names an error, else its last line), with the exit code beside it when the agent gave one; one a stop cut short is not a
  failure. A turn that ends on a failed call, with nothing said after it, shows that call under its words too, as in Orca, so it doesn't pass for done. A call that took a second or more says how long. A call's tap shows its
  output (without the terminal's colour codes, as Orca shows it; a command that still runs shows its newest lines where its computer
  sends them), and **Show full output** fetches it whole. A message steered into a running turn
  (Send now on a queued one) shows where the turn took it in, as in Orca: the computer scopes it to that turn, and the
  turn's work before it folds into its own "Worked for …" row (its last reply shown), the work after it into the next.
- **Plan:** the plan an agent keeps while it works (Codex's plan, an ACP agent's steps) is a card titled "Plan" in
  its turn. A plan of checklist lines only is drawn as a checklist, as in Orca: a done step with a check, the running
  one marked and in bold, the rest dashed; any other plan reads as Markdown.
- **Files changed:** a turn that edited files ends with a card once it settles, as in Orca mobile: "2 files
  changed +42 −1" over the files, each with its name, folder and counts (the first 5, then **Show N more**). A file written
  again shows only the lines that changed, where the chat's host sends the edit's real diff. A tap on a file opens its diff in
  the card, with **Open file** under it; a tap on the card's header folds it. There is no card where the chat's computer has
  Orca's own setting for it off (read when the chat opens).
- **Silent answers:** `NO_REPLY`, a bot's word for having nothing to say, never shows, nor while it is written, nor as a card's last
  message. A turn that did nothing else leaves no row; one that ran tools keeps its steps; one that changed files ends with their card; and
  when you were the one who asked and no file changed, it reads "Nothing to report". Outside a bot's chat only that exact word counts, so an
  answer such as `NO_REPLY.md` shows.

  | The files card (light) | (dark) |
  |---|---|
  | ![](screenshots/phone-files-card-light.png) | ![](screenshots/phone-files-card-dark.png) |
- **Copy:** a quiet button under each finished reply puts its markdown, as the agent wrote it, on the clipboard; next to
  it **↑** ("Scroll this message to top", as in Orca mobile) puts the reply's start at the top of the view, and the
  transcript stops following the latest until you scroll back down; then the time the reply arrived (a live reply has
  none of them). The same button sits under each of your sent messages, on the bubble's right edge: it copies the message
  as you wrote it, attachment references included (`@path`, as Orca copies it); an image-only message and one still
  sending have none. Your own sent messages show their time, small and muted, at the bottom of the bubble (none while one is
  still sending). Today's messages show the time only; older ones add the date. The time is not part of Copy or Quote.
- **People of a chat app:** in a chat somebody wrote in through Slack, Teams, Discord, Lark or a plugin's app, the tags the agent writes for
  that app (`<@U0123>`, `<#C0123|general>`, `<!here>`) show as names ("@Ana", "#general", "@here"; "@user" when the name isn't known).
- **Emoji codes:** `:rocket:` or `:white_check_mark:` in a message's words shows as its emoji, as in Orca mobile, for the codes agents and
  chat apps write most (lib.js `EMOJI`); in code, a path, a time or a link's address it stays as written, and so does a code not in that list.
- **A start that failed:** why the agent could not start shows as a line until the agent runs again, another start fails or the chat is
  cleared; then it leaves the chat, as in Orca. One that a setup step fixes (a sign-in, an install, a model to pick) stays.
- **Safety checks:** when the agent's provider stops a reply after a safety check (Codex and Muse say so), the line says what helps: rephrase the
  message and, if it keeps happening, start a new chat.
- **A command or skill a message opens with** (`/review the diff`; `$deploy` in a Codex chat) is marked in the sent message as a mention is, as in Orca.
- **Insights:** the "★ Insight" block Claude Code's output styles write between two rules shows as a quote titled Insight, also
  while it is being written, as in Orca.
- **Copy a block:** under each quote and code block of a finished agent reply (or an opened agent message) sits the same quiet Copy button: a code block copies its code as written, a quote its markdown without the `>` markers. A nested quote has no button of its own; a code block inside a quote does. A code block also has a Wrap button (`aria-label` "Wrap lines", `aria-pressed` shows the state) beside Copy: one setting for the whole app, kept on the device and off by default, that wraps long lines in every code block instead of scrolling sideways.
- **Live:** the reply's text grows while the agent writes it, and an end that would show raw waits for its next words (a
  list mark or heading with no word yet, a table before its `|---|` row), while bold, strikethrough, code and links read as such
  from their first word; while it works and the field is empty, the composer's
  Send button is **Stop** (■) and ends the turn; with text in the field it is Send again, which queues. "Working"
  shows once, in the steps row. The ↓
  button jumps to the latest when you have scrolled up.
- **Composer:** one rounded box, as in Orca mobile. Empty and unfocused, it is one row: **+**, the field ("Ask
  anything") and Send. Focused, or holding text, attachments or a quote on offer, it opens: the field on top at full
  width (it grows with the text up to 15rem, then scrolls inside) and a toolbar under it with **+**, the model chip,
  Copy all and Clear (with text) and Send. It stays open when the focus leaves while it holds something, and closes
  only when empty and unfocused (lib.js `composerOpen`). The transcript stays at the latest while the box opens,
  closes or grows and while the keyboard opens. A message sent while the agent waits on a prompt is queued: queued
  messages show above the box, each with a delete button on the left and **Send now** on the right, apart so one isn't
  hit for the other. Delete takes two taps, as Clear: the first turns it red ("Tap again to delete") for 3 s, a second
  in that time deletes. Send now has the computer steer the message into the running turn, or interrupt the turn and
  send it (the button shows a stop icon and "Interrupt & send" when it will stop the turn); the message leaves Queued
  at once and shows in the transcript as a dimmed bubble while the turn has yet to take it in (the host marks the
  queued message `steers`, lib.js `steering`), then as the computer's copy. With two queued messages or more, the
  Queued header has **Send all**, as Orca's: the computer sends the whole queue as one message, into the running turn
  while the agent works (where the host takes that, `agent-session.queue-batch-live.v1`; else it waits for the turn to
  end). While it can't, the button is disabled with Orca's reason under it ("Answer the pending request before sending
  the queue.", "A queued message must be delivered separately." for another agent's mail or a send of Orca's own, …; lib.js `sendAllOffer`,
  `sendAllWhy`). At a usage limit the computer would refuse a queued message until the time the limit's card names, so its Send now is
  not there until then, and with two or more the header has **Delete all**, which asks first and says how many go. A send of Orca's own waiting there (an automation's run, say while a usage limit holds the queue) says
  what it is ("Automation · Morning triage"; lib.js `queuedLabel`). **Send empties the field at once** (and its draft, and
  closes the open box): the message shows in the transcript right away as a dimmed bubble with a small clock, or in
  Queued with the clock while the agent is busy, without waiting for the computer to take it. A message written while the agent works keeps
  its place behind the ones already waiting, also when a usage limit ends the turn first (on newer hosts). When the computer's copy
  arrives it replaces the dimmed one (lib.js `settlePending`: the first newer message with the same text; an accepted
  send nobody echoes within 2 minutes just loses its dimmed copy). If the computer refuses the send, the dimmed bubble
  goes, the text and attachments come back into the field and the error toast shows; if you typed something new
  meanwhile, that stays and the bubble stays too, as "Not sent" with **Restore** (puts the failed text before what you
  typed, with its attachments) and a remove button. A message still on its way
  is there again when you leave the chat and come back. What you type is kept as a draft per chat in the phone's
  `localStorage`: it comes back (caret at the end) when you reopen the chat, switch chats, reload or close the app,
  and is cleared once you tap Send. Attachments already uploaded are kept with the draft as their reference on the
  computer (path, name, whether it is an image; never the file), and come back ready with the thumbnail read again
  from the computer; without a connection it stays, with a plain icon, and one the computer says it no longer has is dropped
  with a toast. An upload goes on when you leave the chat for another, and ends with the page. One that failed shows
  **Retry** beside its remove button, and goes up by itself when it only lacked the connection and that comes back. **An
  image pasted in the field** (a screenshot, an image copied in another app) is attached as one picked with +, in the app
  and in any browser that hands it to the page; text pastes as text, and cells copied from a spreadsheet paste as their
  text. A file goes as an image when its first bytes are a PNG, JPEG, GIF or WebP, whatever its name says; anything else
  (HEIC too) goes as a file. Removing an attachment, Send and a refused-then-restored send update the draft; Clear empties the
  text and the draft's text, and the attachments stay in the field and the draft. Drafts older than 30 days are
  dropped and only the 50 most recent are kept. Orca's suggested reply shows as a `↳` line above the field
  whenever the field is empty and the chat is idle (not working, no pending approval or question), as Orca's composer:
  a tap fills the field, selected, and so does a swipe right on the line or on the empty field under it (as Orca's
  swipe to accept; not from the screen's left edge, which is the system's Back), and the line is back each time the
  field is empty again, until Orca clears or replaces the suggestion. It comes on the open chat's own stream (`chat.frame {suggestion}`); a host that doesn't send
  it there falls back to the card's ↳ line. The model chip shows the model and its reasoning effort ("Opus 5.5 · High"; "Opus 5.5 → Sonnet 5.5 · High" once another
  model answers in the picked one's place, which the sheet says too), the permission mode's
  shield and, while it is on, Plan first's bulb; a tap opens the sheet with the model, the effort, the permission mode
  and Plan first. A chat whose computer says which model each row runs (Claude's) lists each family's newest release, with the older ones
  under **More models** (open when the chat uses one), as in Orca; "Opus" is not listed beside the Opus it stands for. The effort lists only the levels the current model offers, and is hidden when the host or the
  model offers none. **Ultracode** is a switch of its own under the levels where the chat's computer has it so (Claude Code from 2.1.284): it keeps
  the level, and the chip says it while it is on; an older one lists it as the last level. A model, an effort or Ultracode the chat took is told to the computer, as Orca's phone does: a bot's chat keeps
  it on the bot (from its Home Chat only, on newer hosts), and a Codex chat's pick is what the next new Codex chat starts with; when the
  computer could not save it, a toast says so, and another one when its answer never came and it may have.
- **A model that needs a newer Claude Code or Codex:** where that program is your own (not Orca's copy) and too old for a model, a row under
  the model list names the model and the version it needs, with **Update**: the computer updates the program, and the model joins the list.
  A model refused in the chat for the same reason has the same button on its line, which then says whether to send again or to start a new
  chat (a Claude chat needs a new one only on an older host, or while work of it runs in the background). A failed update says what went wrong, with **Try again**. Where Orca can't run the update there is the command to copy, the page to
  open, or only the reason. Nothing shows for a workspace over SSH, or on a computer whose Orca doesn't let phones ask.

  | Collapsed (light) | Open (dark) | Grown, scrolling (dark) | An empty chat (light) |
  |---|---|---|---|
  | ![](screenshots/phone-composer-collapsed-light.png) | ![](screenshots/phone-composer-open-dark.png) | ![](screenshots/phone-composer-grown-dark.png) | ![](screenshots/phone-chat-blank-light.png) |
- **An empty chat** (a new one, or one with no messages yet) shows the agent's mark and "Start a chat with Claude"
  (the agent's name for Codex and the others), centred in the room above the composer, also with the keyboard open.
  Not while loading or on an error.
- **Full-screen editor:** once the text passes 3 lines, an expand button (⤢, 44×44) appears in the field's top-right corner. It opens
  an editor over the chat: a top bar with a collapse button and the chat's title, the text filling the screen
  (it scrolls on its own and sits above the on-screen keyboard, sized from `visualViewport`), and Send at the bottom
  with the model chip and the attachments count when they fit. It opens with the composer's text and selection,
  focused; every edit is the composer's text and the same draft. The collapse button, Android's Back (the first Back
  closes the editor, the next leaves the chat) and Escape close it and keep the text in the composer; as a
  full-screen sheet it does not drag to close. Send from the editor sends like the composer's Send and closes it.

  ![The composer with the expand button](screenshots/phone-composer-expand-light.png)
  ![The full-screen editor, dark](screenshots/phone-editor-dark.png)
- **Quote:** the quote mark under a finished reply, next to its Copy, adds the whole reply to the end of the message (not in a group
  member's chat). For a part of one, selecting text in a message (Android's handles) shows a bar above the field, as in Orca: the quote mark,
  the selection on one line and **Quote**. Its tap adds the selection to the end of the message as a Markdown quote,
  every line starting with `> `, after a blank line, with an empty line below where the caret waits; the draft is
  saved and the selection cleared. Only text in the transcript counts (not the header, the field or a sheet); the
  bar replaces the suggested reply while it shows and goes away when the selection does. The full-screen editor
  covers the transcript, so quoting happens from the composer.
- **Lists and code blocks:** Return in the composer or the editor adds a newline, as always, and in Markdown it does
  what Orca's composer does: after a list item's text it starts the next item (`- `, `* `, `2. ` counting on, `- [ ] `
  after a task), on an empty item it ends the list (a nested one becomes its parent list's next item), and inside a
  fenced code block (```` ``` ```` or `~~~`) it keeps the line's indent, where a `- ` is code and not a list. Send still sends.
- **Hidden characters:** what goes into the field (a paste, a drop, a keyboard's insert, a quote) loses the characters
  that can hide text from the person reading it, the set Orca strips: Unicode tags (except the England, Scotland and
  Wales flags), zero-width characters, direction overrides and isolates, control characters and other invisible ones.
  Those real text needs stay: a joiner inside an emoji sequence or a word of a script that joins (Arabic, Indic…), a
  direction mark in right-to-left text, a variation selector on an emoji, an ideograph or a Mongolian letter. Line
  breaks become plain newlines. A toast says how many went and why ("3 hidden characters removed. Hidden characters
  can carry instructions you can't see.").
- **Quote lines in the field:** lines starting with `>` show muted with a rule, as quotes read in the chat, in the
  composer and the editor. A backdrop the field's size draws the text while the field's own letters are transparent,
  so typing, the keyboard, its composing underline, selection and scrolling stay the native field's.
- **Copy all and Clear:** in the open composer's toolbar, between the model chip and Send, while the field has text:
  Copy all copies the whole text ("Copied"); both are in the editor's top bar too. Clear's
  first tap turns it red ("Tap again to clear"); a second within 3 s empties the field and the draft, and
  attachments stay.

  | Quote bar (light) | Quote bar (dark) | A quote in the field (light) | A quote in the field (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-quote-bar-light.png) | ![](screenshots/phone-quote-bar-dark.png) | ![](screenshots/phone-quote-composer-light.png) | ![](screenshots/phone-quote-composer-dark.png) |

  | Copy all and Clear, armed (light) | (dark) | The editor (light) | The editor (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-composer-tools-light.png) | ![](screenshots/phone-composer-tools-dark.png) | ![](screenshots/phone-quote-editor-light.png) | ![](screenshots/phone-quote-editor-dark.png) |
- **Background work:** while work this chat started still runs, a pill over the composer, centred, sums it up in
  Orca's words (with a spinner; a raised hand when one of them waits for you). It counts every background task the
  agent left running in this chat, as Orca desktop and Orca mobile do (subagents, workflows, shell commands such as a
  dev server, monitors), and the Orca workers the chat dispatched (each usually in its own child workspace, often on
  another machine), which count as agents. Several kinds give one segment each, in Orca's order ("3 agents · 1 shell ·
  1 monitor"; past three kinds, "5 background tasks"); one kind adds its states in grey ("3 shells — 2 working,
  1 waiting"), the reason when they all need you ("2 agents waiting — needs approval"), and for a lone shell command
  how long it has run ("1 shell command — 4m 12s", ticking). Once nothing of it runs, the pill counts what the chat's
  subagents and workflows did ("7 done"), by Orca's rules: a subagent that ended well is one, until your next message; a
  workflow counts the agents it finished, and stays past it. Failed workflow agents are beside it in red ("1 failed"), also
  while other work runs, until your next message; those of a workflow that still runs stay as long as it does.
  A tap opens the *Running* sheet (*Finished work* when nothing runs): *Workflows*, *In the background*,
  each task with its kind's icon, its description, its kind ("Background command", "Background monitor"…), Orca's
  word for its state (working, monitoring, waiting, blocked, done, stopped, status unavailable) and how long it has
  run; *Workers*, the running workers (waiting for you first, then the longest running); and *Done recently*, the
  workers that ended in the last 30 minutes, each worker with its state, machine and how long it has run or when it
  ended, and the finished subagents, each with how long it took and what it said last. A worker whose chat the phone can
  open is a tap away (Back returns here). No pill when nothing runs and nothing finished.

  A workflow says where it is as Orca mobile does ("Phase 2/3 · Review · 3/6", the agents done of those dispatched in that
  phase), its failures in red and its time; one that ended, its whole count. A tap opens it into its phases, each with
  its state and count (a phase where something runs or failed is open already), and a phase into its agents: the failed ones first,
  each with its state, the tool it runs now, its model, tokens and time, and its error. A phase shows five agents and
  **Show more** the rest; "2 more not listed" are agents the computer counts but did not send. An agent still open when its
  workflow failed counts as failed if it had started, else as not run; stopping a workflow fails nothing. A computer
  whose Orca doesn't send phases or finished work shows the workflow as any other task, and no finished ones.

  | The pill (light) | (dark) | The sheet (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-subagents-light.png) | ![](screenshots/phone-chat-subagents-dark.png) | ![](screenshots/phone-chat-subagents-sheet-light.png) | ![](screenshots/phone-chat-subagents-sheet-dark.png) |

  | Finished work (light) | (dark) | A running workflow (light) | (dark) | Its phases and agents (light) | (dark) |
  |---|---|---|---|---|---|
  | ![](screenshots/phone-workflow-done-light.png) | ![](screenshots/phone-workflow-done-dark.png) | ![](screenshots/phone-workflow-sheet-light.png) | ![](screenshots/phone-workflow-sheet-dark.png) | ![](screenshots/phone-workflow-phase-light.png) | ![](screenshots/phone-workflow-phase-dark.png) |

  | 320 px, pt-BR: finished work | A running workflow | Its phases and agents |
  |---|---|---|
  | ![](screenshots/phone-workflow-done-320-light.png) | ![](screenshots/phone-workflow-sheet-320-light.png) | ![](screenshots/phone-workflow-phase-320-light.png) |
- **The chat's tasks:** with [Tasks](#tasks) on, a small pill at the left of that same row has the Tasks icon and how many
  open tasks have this chat (not done), whether they were asked here, are worked on here or only asked this chat something, in any
  profile. It is there whether the agent works or not, and leaves the pill above where it is; with no open task there is none. In
  the waiting colour, with a raised hand, one of them asks you something. A tap opens *Tasks of this chat*: the open ones as the
  Tasks tab's rows, those in progress first, then the last change first, and the done and dropped ones folded under "2 done · 1 dropped". A row opens the
  task's page, and Back returns to the message you were reading, with your draft. The number and the open sheet follow each
  change with no reload.

  | While the agent works (light) | (dark) | One asks you something (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-tasks-working-light.png) | ![](screenshots/phone-chat-tasks-working-dark.png) | ![](screenshots/phone-chat-tasks-waiting-light.png) | ![](screenshots/phone-chat-tasks-waiting-dark.png) |

  | The sheet (light) | (dark) | Idle (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-tasks-sheet-light.png) | ![](screenshots/phone-chat-tasks-sheet-dark.png) | ![](screenshots/phone-chat-tasks-idle-light.png) | ![](screenshots/phone-chat-tasks-idle-dark.png) |

  | 320 px, pt-BR | A chat with no open task |
  |---|---|
  | ![](screenshots/phone-chat-tasks-320-light.png) | ![](screenshots/phone-chat-tasks-none-light.png) |
- **Tasks on a message:** a task goes with a message as a card above the field, in the row of the photos and files: its state's
  icon, its title and its state, and ✕ to take it off. **Resume in the chat** puts one there, and so does the **+** beside each task
  in *Tasks of this chat*, one tap each without leaving the sheet; a check marks those already on the message, and a tap on it
  takes one off. A tap on a card shows, word for word, what it sends: [the task's record](tasks.md#resuming-a-task), written when the message
  goes, after your words. A message with one task is as long as you like; one with several has at most 9,000 characters, words
  included, and each record shortens to fit. Past that the app says so, and adds or sends nothing. Cards stay with the
  draft, with a message saved for later and through a reload; Clear leaves them, as it leaves files. The full-screen editor counts them with the attachments.

  On a sent message the record is a card too, on every device and on messages sent before there were cards: the title and
  the state the task has now, and a tap opens it. A task that left the list keeps the title and state it was sent with, and
  opens nothing. The Queued list, the chat's card on the board and notifications say your words and the tasks' titles; Copy copies your
  words, and Edit gives both back. A record that lies in the field as text is sent as it is. With Tasks off there are no cards: those
  in a draft wait unseen and unsent, and a sent record is its text.

  | One task (light) | (dark) | Three (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-cards-one-light.png) | ![](screenshots/phone-chat-cards-one-dark.png) | ![](screenshots/phone-chat-cards-three-light.png) | ![](screenshots/phone-chat-cards-three-dark.png) |

  | Sent (light) | (dark) | The chat's tasks (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-cards-sent-light.png) | ![](screenshots/phone-chat-cards-sent-dark.png) | ![](screenshots/phone-chat-cards-sheet-light.png) | ![](screenshots/phone-chat-cards-sheet-dark.png) |

  | 320 px, pt-BR: one | Sent | The chat's tasks |
  |---|---|---|
  | ![](screenshots/phone-chat-cards-one-320-pt.png) | ![](screenshots/phone-chat-cards-sent-320-pt.png) | ![](screenshots/phone-chat-cards-sheet-320-pt.png) |
- **Saved for later:** the bookmark in the open composer's toolbar, before Copy all, shows while the field has text or an attachment.
  One tap moves the whole message (text, quotes, mentions, attachments) to this chat's list and empties the field, with **Undo** in
  the toast. It waits while an attachment is uploading; one that failed to upload stays in the field. A pill at the right of the
  same row counts the chat's saved messages, and is there only while it has any (the jump button then sits above it). A tap opens
  *Saved for later*, newest first: how each message starts, when it was saved and its attachments. A tap on one puts it back in
  the field and takes it off the list; what the field held takes its place there, so nothing is lost. **Remove** has Undo too.
  Nothing is ever sent by itself. With two or more saved, **Send all as one message**, under the list, sends them together: the oldest
  first, each its own paragraphs, with all their quotes, mentions, files and tasks (a task or a file that is on two goes once). It goes
  as any message, queued while the agent works; what the field holds stays there. The list empties once the chat's computer has the message:
  its reply, or the message's copy in the chat, whichever comes first, so a slow reply, a dropped connection or a closed app leave nothing
  behind. Until one of them says, the list offers no second Send all. Refused, it stays whole and the app says why. A message with several
  tasks keeps its limit of 9,000 characters: past it nothing is sent. The list stays on this phone, beside the drafts (`ab.chat-later`),
  with no age limit.

  | The composer (light) | (dark) | The three pills (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-later-composer-light.png) | ![](screenshots/phone-chat-later-composer-dark.png) | ![](screenshots/phone-chat-later-row-light.png) | ![](screenshots/phone-chat-later-row-dark.png) |

  | The sheet (light) | (dark) | 320 px, pt-BR |
  |---|---|---|
  | ![](screenshots/phone-chat-later-sheet-light.png) | ![](screenshots/phone-chat-later-sheet-dark.png) | ![](screenshots/phone-chat-later-320-light.png) |

  | Send all as one message (light) | (dark) | 320 px, pt-BR |
  |---|---|---|
  | ![](screenshots/phone-chat-later-send-light.png) | ![](screenshots/phone-chat-later-send-dark.png) | ![](screenshots/phone-chat-later-send-320-pt.png) |
- **Mentions (`@`):** typing `@` at the start or after a space opens a list above the field, in three groups:
  - **Agents:** the owner's Orca agent sessions on every machine the board reads (not this chat), by their title, with
    their workspace (or bot), machine and last activity; the ones picked lately first, then the most recent. Picking
    one sends `@<title> (orca_session_id:<id>)`, which the chat's agent reads as that session's address (Orca mobile
    has no agents in its list; this is ours).
  - **Bots** (where the chat's computer serves its bots to phones): every bot that computer can ask, its own first, then
    those of the computers paired with it, as Orca mobile offers them; paused ones stay out. Each shows what it is for
    ("For: …", from its SOUL.md, as Orca mobile shows it), after its computer's name when it lives on another one
    ("Build server · For: …"). Picking one sends Orca's own `[Bot: <name>](bot:<id>)`, with the computer after the id for
    a bot of another one, and the chat's computer tells the agent who the bot is and how to ask it. Where the computer
    takes them, its own bots' **›** lists a bot's chats (its Home first, then the newest, those that take messages now),
    and picking one sends `[Bot: <name>](bot-chat:<bot>/<chat>)`. Orca has no address for a chat of another computer's
    bot, so those rows have no **›**: the bot is asked in its Home Chat. The other computers' bots join the open list as
    they answer (3 seconds at most); a computer that is away has none in it.
  - **Files:** the chat's workspace's files and folders as its computer ranks them for what was typed (none once the
    text has a space); a pick goes in as `@path`.

  Each word typed must start a word of the name (a bot's purpose counts too): "mcp dev" finds "MCP Developer". An agent
  or a bot shows in the field as a chip ("@MCP Developer"; a bot's chat "@Researcher › <its title>") that Backspace
  removes whole, and comes back as a chip in the sent message. The draft, Copy all and a refused send keep the full
  text, so the mention survives a reload (a bot's chat then reads "chat <id>" until the list is read again). The list
  is the composer's only: the full-screen editor keeps the chips but has no list.

  | The list (light) | A bot's chats (light) | Chips in the field (dark) | The sent message (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-mentions-light.png) | ![](screenshots/phone-chat-mention-chats-light.png) | ![](screenshots/phone-chat-mention-field-dark.png) | ![](screenshots/phone-chat-mention-sent-dark.png) |

  | Bots of two computers (light) | (dark) | Another computer's bot, sent (light) | (dark) | 320 px, pt-BR |
  |---|---|---|---|---|
  | ![](screenshots/phone-chat-mention-peers-light.png) | ![](screenshots/phone-chat-mention-peers-dark.png) | ![](screenshots/phone-chat-mention-peer-sent-light.png) | ![](screenshots/phone-chat-mention-peer-sent-dark.png) | ![](screenshots/phone-chat-mention-peers-320-light.png) |
- **+:** Photos and Files (the phone's picker; photos show a preview while they upload to the chat's computer),
  Commands and skills (the chat's `/` list; a tap puts `/<name>` in the field; a skill whose author
  gave it a title, as Codex's may have, shows the title with its name under it) and Plan first.
- **`/usage`:** as in Orca mobile, Orca's own command, first in the `/` list where the chat offers it (its computer's
  Orca serves `agentSession.accountUsage` to paired devices and the chat's options report `accountUsage`: Claude,
  Codex and Antigravity chats on that computer). Sending `/usage` alone opens a sheet instead of reaching the agent:
  the account the chat runs on, then each usage window (5h, 7d, Fable's week, a model pool) with its meter (green,
  amber from 60%, red from 80%), percent used and when it resets. A reading Orca can't take says why (no quota for
  the account, pay per use, an old Codex or an API key) and a failed one offers Try again. Reset credits stay in Orca.
- **`/plan`:** in a chat whose agent has a plan mode (the chat's options report `interactionMode`, which also gives
  the sheet's Plan first), `/plan` at the start of the message is Orca's own command, as in Orca mobile: alone it
  turns plan mode on and sends nothing; with words after it (`/plan fix the crash`, on the same line or the next) it
  turns plan mode on and, once the computer took that, sends the words without the command. If the mode can't change,
  nothing is sent and the text stays in the field. A skill of that name picked in **Commands and skills** is sent as the skill, also from a
  draft or a message saved for later. `/default` turns plan mode off the same way in the chats whose agent
  has it in Orca: Codex, Copilot, Kilo, MiMo Code, MiniMax Code, OpenCode and ZCode. Where
  the agent has no plan mode, `/plan` goes to the agent as written.

  | `/usage` (light) | (dark) |
  |---|---|
  | ![](screenshots/phone-chat-usage-light.png) | ![](screenshots/phone-chat-usage-dark.png) |
- **A bot's seat in a group chat:** it takes messages through the group only. Its chat reads, can be stopped and takes answers
  to the agent's prompts; the field says "Send messages in the group chat.", its card offers no reply or suggested
  reply, its Inbox row no Go ahead, and the engine refuses a message with the same words.
- **Permissions and questions:** a permission card shows what the agent asks to run, with its options (Allow, Allow
  for this session, Deny). A plan the agent asks to carry out (Claude's plan mode) reads as Markdown, with its file
  under it. Under the options, as in Orca mobile, a field takes your own words ("Tell Claude instead…", for a plan "Or
  tell Claude what to change…"): with words in it, the options give way to "Your note goes with Deny" and one button,
  **Deny and send** (for a plan **Send and keep planning**). An agent that takes words with a decline (Claude) gets
  them as its reason; any other gets the decline, then the words as a message: into the running turn when the agent takes
  messages mid-turn and nothing else waits for your answer, else queued as the next one. An edit the agent asks to make
  reads as a diff, in colour, where the chat's computer sends it as one. A double tap answers one card only: the next one, which moves under the finger, takes no tap for half a second. A finger's tap counts on a card's buttons, Send, Stop, Send now, Send all and a limit's
  buttons only when the button had been there for 0.4 s as the finger came down: a request that just arrived, the queued message that moved up, or Stop
  where Send was takes none, as in Orca. A double tap on Back is one step. The answered card shows the
  words under the answer. An answer half given and a note not sent yet stay on the phone, also when the app closes, until the request is
  answered. A question card shows each question with its options, and a free-text field when the
  question takes one; **Send answer** sends them. Nothing is sent without a tap.
- **Sign-in requests:** when the agent (or one of its MCP servers) asks you to sign in on a web page, Orca's URL
  request, the chat shows a **Sign-in requested** card, as in Orca mobile: what the agent says it is for, the page's
  host (in its real, punycode form, so a look-alike domain shows as what it is) and the whole link. **Open sign-in
  page** opens it in the phone's browser and tells the agent you opened it; **Decline** refuses. Only http and https
  links open. Once opened, the card says "Opened the sign-in page in your browser." with **Open again**; when the agent
  says the sign-in finished, it becomes one line, "Sign-in finished".

  | A sign-in request (light) | (dark) |
  |---|---|
  | ![](screenshots/phone-chat-signin-light.png) | ![](screenshots/phone-chat-signin-dark.png) |

  | A plan (dark) | Words with a decline (light) |
  |---|---|
  | ![](screenshots/phone-chat-plan-dark.png) | ![](screenshots/phone-chat-decline-light.png) |
- **Edit and resend:** the pencil under one of your sent messages takes the chat back to it, as Orca mobile's Edit. A sheet
  asks first ("Rewind to here?"): the message and everything after it are discarded, for every phone and computer that
  shows the chat, and the message returns to the field, with its photos and files, after anything already typed there.
  Where the chat's computer keeps file snapshots, **Also rewind workspace files** (on when that message has one) undoes the
  file edits made since, yours included; without a snapshot the switch is off and says why. The pencil shows where that
  computer takes a rewind from a paired device and the chat's agent can go back, on messages that started a turn: not on
  one that joined a running turn, one the agent never took, or anything before the last `/clear`, and never in a group
  member's chat. It is dimmed while the agent works, asks something, has background tasks or has messages queued (one that
  came back to you, or whose send failed, does not count), and a tap says so. A rewind the computer refuses says why and changes nothing. If the answer is lost, the message returns to the
  field anyway and the chat says that Orca couldn't confirm it.

  | Edit and resend (light) | (dark) | Back in the field (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-rewind-light.png) | ![](screenshots/phone-chat-rewind-dark.png) | ![](screenshots/phone-chat-rewound-light.png) | ![](screenshots/phone-chat-rewound-dark.png) |
- **Usage limits:** a turn a usage limit stopped ends in a card, as in Orca mobile: the limit ("Session limit",
  "Weekly limit"…) and when it resets ("Resets 3:40 PM", "Reset" once past): the time the chat's computer really waits for, when it
  says another than the limit's own, and none once another account has room before that. On the latest one, while nothing was
  sent since (a background task's notice alone doesn't count, as in Orca): when the chat's computer will continue the chat by itself at the reset, an **Auto-continue** switch
  turns that off and back on (only where that computer takes the change from a paired device), with the time on it when another
  account's limit resets sooner ("Auto-continue at 2:10 PM"); from the reset on,
  **Continue** sends Orca's own words ("Continue where you left off. Retry with the same models you were using,
  including for subagents."). When the chat moved to another account that is out too, the card names that account and
  its reset. While Orca moves the chat to another saved account, one line says so ("Claude hit its usage limit ·
  switching accounts…") instead of the card.
- **Compaction:** where the agent compacted its context, a quiet line across the transcript says so with the sizes
  ("Context compacted · 182.4k → 40.1k tokens"; "while idle" when it happened between turns); while it compacts, the
  line has a spinner and says "Compacting context…"; one that failed says why, in red ("it could not free enough space").
- **Files a bot sent to its chat app** (Slack, Telegram…) while it worked show in its chat, as in Orca mobile: the words that
  went with them, the images, and a chip for each other file, which opens when the chat's computer kept a copy.
- **Your hooks:** what a Stop hook told the agent when it sent it back to work is one line, "Hook: Run the tests before you finish.", after the
  reply it answered, which stays in sight; a longer message opens with a tap.
- **Folded notices:** Codex's own configuration and deprecation notices, and the chat going on in a new agent session
  ("New Claude session", with "earlier messages weren't carried over" when they were not), are one line across the
  transcript; a tap opens the full text. The automation cards Codex writes into a reply for its own app are left out.
- **Provider retries:** while the agent's provider retries a failed request, the running line at the end says why and
  when, in Orca's words: "Rate limited · retrying in 8s (2/10)", "Server busy", "Connection problem", or "Temporary
  error" with its HTTP status; "(#2)" when the provider doesn't say out of how many. It shows over "Compacting context…" and leaves when the retry does.
- **Agent and model switches:** where the chat changed agent or model, a quiet line names both ends by model ("Opus 5.5
  → Sonnet 5.5"), then "via CLI" when the change came from the command line, and when. An older switch names the agents
  ("Claude → Codex").

  | A usage limit (dark) | Compacting (light) | Steps (light) | Copy your message (light) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-limit-dark.png) | ![](screenshots/phone-chat-compacting-light.png) | ![](screenshots/phone-chat-steps-light.png) | ![](screenshots/phone-chat-copy-message-light.png) |
- **Files the agent cites:** a path in a reply or another agent's message (in `code` or plain text: absolute,
  `~/…`, a Windows drive, or relative to the chat's folder with an extension, like `docs/shot.png`) is a link when
  the file is on the chat's computer, inside the workspace or anywhere else on it (Downloads included); a path that
  isn't there stays text. A line or a range after it (`src/app.ts:12-20`) is part of the link's words. A file a Codex reply cites in its own notation (`:codex-file-citation{…}`) is the same link, by the file's
  name. A tap opens an image full screen (pinch or double tap to zoom, drag to pan, a swipe down or
  Back closes), a video or a sound in the player (it seeks), a text, code or Markdown file in a
  scrollable view; a PDF and anything else download with their name (the phone offers to open them). A long press on the link, or **⋯** in the viewer, offers
  **Download** and **Copy path**, and **Copy image** when it is one. Orca on that computer decides what may be read (see Files in the chat below); the
  phone keeps nothing of these files.
- **Attachment chips:** the files you attach in Orca are `@path` tokens in your message. The phone leaves them out of
  the text and shows one chip per file (icon and name) under it, in the same bubble. A chip opens like a file link
  (tap, or long press for **Download** and **Copy path**); when the chat's computer can't find the file it stays a
  plain chip. Ordinary `@` words, e-mails and paths in code stay text (`splitAttachments()` in `lib.js`, Orca mobile's rules).
  The `[Image #1]` marks Orca's desktop app writes where a photo was placed leave the text the same way: the photo shows above it.

  | Attachment chips (light) | (dark) |
  |---|---|
  | ![](screenshots/phone-chat-attachments-light.png) | ![](screenshots/phone-chat-attachments-dark.png) |

  | A reply's file links (light) | (dark) | An image (light) | A text file (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-files-light.png) | ![](screenshots/phone-chat-files-dark.png) | ![](screenshots/phone-file-image-light.png) | ![](screenshots/phone-file-text-dark.png) |
- **Visuals and images:** a reply's `::orca-visual` page (or an image it names in a page's place) shows inline in a sandboxed frame (its own scripts run, it
  never reaches the board), sized to its content; one in the agent's words between its steps is drawn in the opened steps, by its name alone while the turn runs; photos you attached show in your message, and a tap opens them full screen too. An image a turn's steps
  showed the agent (a screenshot it read, an image a tool returned) shows under the steps, as in Orca mobile: a
  thumbnail that loads when scrolled near (a fixed-size frame until then), the copy the agent's read returned if the file
  is gone (agents that give one: `readImagePaths`), the image placeholder if there is none to show (an older Orca, a file gone with no copy), and a tap opens it full screen. There, as in Orca mobile, a swipe left or right (or the round
  buttons at the sides) steps to the chat's next image or the one before, in reading order and without wrapping; the
  header names the one showing. A swipe steps only while the image is at fit: zoomed in, a drag pans it.
  **⋯** has the actions of the image on screen: **Download** (its file name, with the ending its bytes call for when the name has another),
  **Copy image** (the picture itself, to paste in another app or in the message field; always as a PNG, so a moving one keeps its first
  frame) and **Copy path**. Both take the image the screen shows, the phone's own copy when it has one, so they work offline too. A row the browser or
  an older version of the Android app can't do is not there.
  An image that did not come (a slow link, the computer not answering) is tried again after 2, 6 and 15 seconds, then shows
  **Try again** for a tap; it also tries when the chat is connected again. A visual on its way says **Loading…** over its frame until
  all of it is there; what has arrived shows meanwhile.

  | A visual on its way (320 px, dark) | (light) | An image that did not come, over one that is gone (320 px, dark) | (light) |
  |---|---|---|---|
  | ![](screenshots/phone-chat-visual-loading-dark-320.png) | ![](screenshots/phone-chat-visual-loading-light.png) | ![](screenshots/phone-chat-image-failed-dark-320.png) | ![](screenshots/phone-chat-image-failed-light.png) |

  | An image's actions (light) | (dark) | (320 px, light) | (320 px, dark) |
  |---|---|---|---|
  | ![](screenshots/phone-image-actions-light.png) | ![](screenshots/phone-image-actions-dark.png) | ![](screenshots/phone-image-actions-light-320.png) | ![](screenshots/phone-image-actions-dark-320.png) |

  | Stepping through the chat's images (light) | (dark) |
  |---|---|
  | ![](screenshots/phone-viewer-set-light.png) | ![](screenshots/phone-viewer-set-dark.png) |
- **Settings › Tapping a card opens:** Chat (Orca Agents' chat, the default) or Orca mobile. A card's **⋯** always has
  both. Terminal agents, chats on a machine not connected over OrcaLink, and hosts whose Orca offers no chats to
  paired devices open in Orca mobile.

### Kept on this phone

| Updating (light) | Offline (dark) | Clear saved data (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-board-updating-light.png) | ![](screenshots/phone-board-offline-dark.png) | ![](screenshots/phone-clear-saved-light.png) | ![](screenshots/phone-clear-saved-dark.png) |

The app opens at once and reads without a connection, from what it keeps in the browser's storage on the phone:

- **The last board** the engine sent, saved when it first loads and then at most every 5 s. Opening the app shows it
  at once with **Updating…** in the status line, until the engine's own board has loaded and replaces it (no loading
  screen, no empty board in between). When the engine can't be reached (the computer is off, the service is stopped,
  no Tailscale), it stays with **Offline · saved 5 min ago**, and anything that needs the computer (a pill, a reply,
  Close merged, Send) says "This needs a connection to the computer." The app's own files come from the service
  worker's copy.
- **The last tasks**, saved as the engine sends them: the list and each task's page read offline, with the same line.
- **The recent chats:** the newest page of each of the 20 most recently opened chats (what the chat shows first,
  with its cursor to older messages) and what arrived after it, saved as the chat streams (at most every 3 s) and
  when it closes. Reopening one shows it at once and fills in what arrived since: the engine joins its first page to
  what the phone has, as when a stream reconnects. Offline, the chat reads with "Offline · saved …"; the composer keeps
  the draft, and Send says it needs a connection.
- **The bots' apps that are [a page of their own](bot-apps.md#a-page-as-the-whole-app):** the ten opened last, each with its page and the data it had used, under a line that says from when. What the page remembers (4 KB) is kept too.
- **The images and visuals those chats showed:** one seen once shows at once the next time, without waiting for the network, and
  offline. They go with their chat's text, with no time limit of their own.
  - *Room:* 200 MB in all, the least recently seen going first. One file over 25 MB is not kept: it comes from the computer each time.
  - *A file written again:* when the chat is opened or connected again, the last reply's images and visuals are checked against the
    computer's one by one, without their bytes, and one that differs is swapped in place. In older replies the copy is final. Each
    message has its own copy, so a new reply with the same file name leaves the one before as it was.
  - *Not kept:* cited files (PDFs, videos, any file a reply links to), what is attached and not sent yet, and any answer that is not
    the image or visual itself. A visual that loads scripts or fonts from outside needs the network for those.

  | A chat opened offline (320 px, dark) | (light) |
  |---|---|
  | ![](screenshots/phone-chat-offline-media-dark-320.png) | ![](screenshots/phone-chat-offline-media-light.png) |
- **The rest is text:** messages, steps and prompts. No cited files (or their links: a saved chat shows the paths as text until it is
  connected), tool output or diffs. An image with no copy shows **Try again**, a visual with none its title and "Shows once the chat
  is connected.", and a step's output is fetched with **Show full output** once connected.
- **Dropped:** a chat not opened for 30 days, a chat whose card is no longer on the board (checked when the board
  shows every card: List or Projects, no pill, search, machine or profile), and the oldest beyond 20.
- **The drafts, the messages saved for later and the answers half given** (see The chat).
- **Settings › Clear saved data** (the last group of the list) asks first, then removes the board, the tasks, the chats with their images and visuals, the bots' apps, the
  drafts, the messages saved for later, the answers half given and what was shared and is not in a draft yet from this phone. Settings, the Orca mobile ids and notifications stay.

### New screens

When the computer's web files are other than those the open app runs, the app loads the new ones by itself:

- **How it knows.** The engine puts a hash of all its web files and strings in each script, the style and the page as it serves them, and says today's in `hello.web`. The app compares what it runs, so files that came from the service worker's copy count as what they are.
- **When:** at a connection, or 20 seconds after the app left the screen, and only when nothing is lost: no sheet, viewer or Undo on screen, no words in a field (or written in a bot's page), nothing being sent, no file being picked, no touch in the last 10 seconds. It comes back to the same screen and scroll, with the same way back; drafts, comments and half-given answers stay. Inside a bot's page the screen stays, its scroll does not.
- **When there is no such moment** for 30 seconds, a line on the tabs offers it: **New screens are ready**.
- **Never in a loop:** by itself once for each hash, and only after the computer has answered with a file of that hash.

### Open chats in Orca mobile: one id per machine

**Open in Orca mobile** opens a chat with a link to `orca://h/<host id>/session/<workspace>`. Orca mobile names
each computer it paired with by an id of its own (`host-` and a number), chosen on the phone at pairing time. The
board cannot read it, and Orca mobile does not show it today.

- **Settings › Orca mobile ids** (optional; the ids only make **Open in Orca mobile** land on the right workspace;
  the list shows how many are set, "1 of 2") has one field per machine, saved when you leave the field. Paste the machine's id, or any `orca://h/<id>/…` link that
  names it, and **Test** opens that computer in Orca mobile.
- A bot's cards need no id: they open `orca://bot/<bot id>`, and Orca mobile finds the bot's computer itself and
  opens the bot's Home chat (the id comes over OrcaLink, so a machine read through the CLI has none).
- Until a machine has its id, tapping one of its other cards opens Orca mobile's home, where the computer and its
  workspaces are one tap away.
- The ids stay in this browser (they are the phone's, not the computer's).

### Settings

| The list (light) | (dark) | Notifications (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-settings-light.png) | ![](screenshots/phone-settings-dark.png) | ![](screenshots/phone-notifications-light.png) | ![](screenshots/phone-notifications-dark.png) |

| Notifications, Which chats (light) | (dark) |
|---|---|
| ![](screenshots/phone-notifications-chats-light.png) | ![](screenshots/phone-notifications-chats-dark.png) |

The gear in the header opens Settings, a full-screen page at `#settings`: grouped rows, each with its icon, its name,
the current value and a chevron, opening its own screen at `#settings/<screen>`.

- **Preferences:** Appearance (System, Light, Dark) and Text size (90 to 125%).
- **Board:** Notifications (On or Off; see below), Tapping a card opens (Chat or Orca mobile) and Inbox: **Inbox**
  (on by default; off, there is no Inbox and nothing is spent on AI, and only this switch and AI costs show:
  [inbox.md](inbox.md#turning-the-inbox-off)), **All branches** (the conversations the Inbox gathers) and **AI analysis** (on by default; off, nothing is sent to the
  models and new turn ends get the states from Orca, with no brief and no new order; when the monthly limit turned it
  off, it says "Off: monthly limit of US$X reached"). Under the switch, today's line ("Today US$0.0123", then the
  analyses and any failed calls) opens **AI costs**; a note names a key the computer lacks, and without both keys the
  switch is disabled. Under them, the models: **Briefs** and **Order**, each Haiku 5.5 (the default) or Sonnet 5.5,
  with a note that Sonnet writes a little better and costs about 20× more. The computer keeps these settings, so they
  apply to every phone ([inbox.md](inbox.md#costs)).

| Settings › Inbox (light) | (dark) |
|---|---|
| ![](screenshots/phone-inbox-settings-light.png) | ![](screenshots/phone-inbox-settings-dark.png) |

- **Tasks** (`#settings/tasks`): the computer's switch for the list of what you asked your agents to do ([tasks.md](tasks.md)),
  off by default, today's spend (it opens AI costs) and the model, with what goes to Anthropic and to TypeSafe
  and when. **Old chats** starts the list from what the chats already
  said: pick the last 7, 30 or 90 days, **See how much there is** (chats, messages, estimated cost; no model is called), then
  **Start reading**, with its progress and **Stop reading**. What was read stays, and starting again goes on from there.

| Settings › Tasks (light) | (dark) |
|---|---|
| ![](screenshots/phone-tasks-settings-light.png) | ![](screenshots/phone-tasks-settings-dark.png) |

  With a [task service](#tasks-from-a-task-service), it says instead where the tasks come from (its host) and when the copy was last updated, and
  has nothing to switch.

| Settings › Tasks with a task service (light) | (dark) | 320 px, in Portuguese |
|---|---|---|
| ![](screenshots/phone-service-settings-light.png) | ![](screenshots/phone-service-settings-dark.png) | ![](screenshots/phone-service-settings-320-pt.png) |

- **AI costs** (`#settings/ai-costs`, from Settings › Inbox or Tasks): what the AI analysis and Tasks spent, computed by the engine from
  each call's tokens, in US dollars with enough decimals for small amounts. Totals for today, the last 7 days, this
  month and last month; the last 30 days as bars stacked by provider (TypeSafe Jev, Anthropic Claude), a tap on a bar
  shows that day's amounts, with the same numbers as a table under it; chips for Last 7 days, This month (the default)
  and Last month, giving that period's spend, analyses, average per analysis, calls and failed calls, and its split by
  model and by project. Calls to a model missing from the computer's price table count as "unknown", never guessed.
  Last, while the Inbox is on, the **Monthly limit** (US$, empty by default), kept on the computer.

| AI costs (light) | (dark) | By model and project (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-ai-costs-light.png) | ![](screenshots/phone-ai-costs-dark.png) | ![](screenshots/phone-ai-costs-split-light.png) | ![](screenshots/phone-ai-costs-split-dark.png) |

- **Devices and apps:** Machines (each machine's state, read-only), Orca mobile ids (see above) and, when Chrome
  offers it, Install app.
- **Help:** About: the version, the engine's protocol and the computer's language.
- **Saved data:** Clear saved data, in red, alone in the last group, with a note on what the phone keeps (see Kept on
  this phone).

Each screen has a back arrow and its title, one sentence saying what it covers, then its controls in groups, each
saying what changes: a switch for on and off, a check for one choice out of a few, longer help as a note under its
group. Changes save at once; there is no Save button. The back arrow and Android's back go screen → list → board,
the list where it was scrolled. A link to a screen (`#settings/notifications`) opens it with the list and the board
under it; an unknown screen opens the list. Everything here is kept on this phone.

### Notifications

The phone gets a notification when an agent needs you, and a tap opens that chat in the app.

- **Turn on:** Settings › Notifications › the **Notifications on this phone** switch. Android asks for the
  permission once.
- **What notifies** (per phone):
  - **Needs you** (on): a permission or question prompt.
  - **Finished** (off): a chat finished with a message you have not read.
  - **Failed** (on): a chat failed or was interrupted.
  - **Bot apps** (on): what a bot tells you from [its app](bot-apps.md). A tap opens the app. When the app told you something in a turn, that
    turn's Finished is not sent. Which chats does not apply, except Only the current profile's projects.
- **Which chats** (per phone; the computer applies them, so they travel with this phone's subscription):
  - **Workspaces without a parent** (on): main checkouts and top-level workspaces.
  - **Bots** (on): the bots' cards.
  - **Only the current profile's projects** (off): when on, the profile the board shows on this phone filters the
    notifications too (All lets everything through).
  - **Child workspaces** (a parent is recorded: the workers and subagents a chat starts): **Only when they fail**
    (default: a failed or interrupted chat, whatever "What notifies" says), **Like the others** (the kinds above) or
    **Never**. A child that needs you follows this choice too.
- **One per change:** a card notifies when it enters one of these states, never again for the same state. A newer
  notification of the same card replaces the older one. Needs you arrives with high priority.
- **The Inbox:** a conversation the Inbox follows notifies when its row enters *Waiting on you*, under Needs you
  (and Which chats), instead of the card's own needs-you or failed note for that turn; a tap opens the chat (the Inbox
  tab when the chat does not open on the phone). A turn end
  the AI analysis moves into *Waiting on you* notifies a few seconds later, when its answer arrives. With the Inbox off,
  every notification is the card's own.
- **Look:** the Orca Agents glyph in the status bar and the notification's small-icon circle
  (`web/icons/badge-96.png`, made by `tools/make-badge.sh`), the app icon on the right.
- **Content:** the card's title; then the state, project and machine; then the question or last message, shortened.
- **A tap** opens the app on `#chat=<card id>`, the card's chat (see The chat). No notification shows while the
  app is open on that chat.
- **Send test notification** sends one through the push service now; while notifications are silenced it says so instead.
- **Blocked:** when Android blocks the app's notifications, Settings says so. Allow them in Android Settings › Apps ›
  Orca Agents › Notifications, then turn them on again.
- The computer sends them only while its `agent-board-serve` service runs. Turning the switch off removes this phone.

#### Silencing

| The notice (light) | (dark) | Silenced (light) | (dark) |
|---|---|---|---|
| ![](screenshots/phone-silence-board-light.png) | ![](screenshots/phone-silence-board-dark.png) | ![](screenshots/phone-silence-settings-light.png) | ![](screenshots/phone-silence-settings-dark.png) |

| Periods (light) | (dark) | 320 px | The notice's sheet | A new period |
|---|---|---|---|---|
| ![](screenshots/phone-silence-periods-light.png) | ![](screenshots/phone-silence-periods-dark.png) | ![](screenshots/phone-silence-320-pt.png) | ![](screenshots/phone-silence-sheet-320-pt.png) | ![](screenshots/phone-silence-add-320-pt.png) |

First in Settings › Notifications. The silence is the computer's: it holds for every phone that computer notifies, the
browser's app and the Android app, whichever phone set it. What each phone chose to be told stays as it is.

- **For a while:** one tap silences for 1, 2, 4 or 8 hours, or pick the hour it ends. The same place then says until when,
  with **Turn back on now**.
- **Periods of silence** repeat: from an hour to an hour, on the days you pick (every day by default). One may cross
  midnight; its days are the ones it starts on. Up to 20, each switched on or off or deleted. The hours are those of the
  phone that saved the period, wherever the phone goes, also across a daylight-saving change; a period from another time
  zone names it.
- **While silenced** no notification arrives, and the Android app's live notification goes away. A notification already on
  the phone stays, and still goes away when its turn moves on. One sent just before the silence to a phone that was off
  can still arrive.
- **At the end,** by the clock or by your tap, each phone gets one notification if agents wait for you ("3 agents wait for
  you"), counting the chats that phone notifies about; none when its **Needs you** is off. It opens the app. What happened
  meanwhile is not told one by one. What the bots' apps held back is named there too; alone, it comes as itself.
- **Turn back on now** during a period ends that one silence; the period holds again the next time it starts.
- **The notice:** while silenced, the first line of every tab says so with the hour it ends, and the day when it is not
  today. A silence that ends inside a period shows the period's end. A tap offers to turn notifications back on or open the
  settings. It shows on a phone whose own notifications are off too.
- **From a shell** on the computer that serves (its engine takes it within a second, and every open app shows the notice):

  ```sh
  ~/.local/libexec/agent-board/agent-board-engine --silence 18:30   # until the next 18:30 on this computer's clock
  ~/.local/libexec/agent-board/agent-board-engine --silence off     # back on now
  ```

**Trying it on the phone:**

1. Open the installed app, Settings › Notifications, switch on **Notifications on this phone** and allow.
2. **Send test notification**: "Orca Agents · Notifications work on this phone." shows within seconds.
3. In a throwaway chat on any machine, ask the agent for something that needs a permission prompt (or a question).
   With the app in the background, the "needs you" notification shows; tap it and the app opens on that card.
4. Turn on **Finished**, let a throwaway chat finish without opening it: a "finished" notification.
5. Turn the switch off: the computer stops sending to this phone.

### The Android app

| First run (light) | (dark) | A reply reached the chat (light) | A new version (dark) |
|---|---|---|---|
| ![](screenshots/android-setup-light.png) | ![](screenshots/android-setup-dark.png) | ![](screenshots/android-chat-light.png) | ![](screenshots/android-update-dark.png) |

The same pages in an app of their own ([`android/`](../android/README.md)), with notifications you can answer. The
browser's app keeps working without it. Android 12 or newer.

- **Install:** open `https://<computer>.<tailnet>.ts.net:<port>/android/orca-agents.apk` on the phone. The first run asks
  for the computer's address (the one `phone-setup.sh` printed). Settings › About › **Change computer…** asks again.
- **Notifications:** the kinds, choices and words of [Notifications](#notifications), turned on in the same screen.
  If the browser's app is still installed with its own notifications on, turn those off, or both notify.
- **Answering from the notification:**

  | | Light | Dark |
  |---|---|---|
  | A permission request: **Approve**, **Deny** | ![](screenshots/android-permission-light.png) | ![](screenshots/android-permission-dark.png) |
  | A command too long to show: only **Deny** | ![](screenshots/android-permission-long-light.png) | ![](screenshots/android-permission-long-dark.png) |
  | The result takes the buttons' place | ![](screenshots/android-approved-light.png) | ![](screenshots/android-approved-dark.png) |
  | A chat that waits on you: **Reply**, and **Go ahead** where the Inbox offers it | ![](screenshots/android-go-ahead-light.png) | ![](screenshots/android-go-ahead-dark.png) |
  | Writing the reply | ![](screenshots/android-reply-light.png) | ![](screenshots/android-reply-dark.png) |
  | Sent | ![](screenshots/android-sent-light.png) | ![](screenshots/android-sent-dark.png) |

  - The text is the [brief](inbox.md#the-brief)'s ask when the conversation has one for that turn, else the last message.
    A brief that comes later updates the notification without a sound.
  - A permission request shows what will run: the command, or the tool's input as its card in the chat shows it. **Approve**
    is there only when all of it is. When it is too long for the message or for the notification on this screen, its start
    and "…" show with only **Deny**; tap the notification to read it whole and approve in the chat. A closed notification
    has one line of it: open it to read the rest.
  - On the lock screen, a phone that hides sensitive content shows the chat's title and **Needs you**, nothing of the
    command or the agent's words. With Android's *Show sensitive content* on, the lock screen shows it all, as for any
    app: turn it off in Android Settings › Notifications, or only for this app's **Needs you** category.
  - A question with one part that takes words is answered by the reply. A plan, a sign-in, a question with several
    parts, a group member's chat and a chat that does not open on the phone have no buttons: a tap opens the chat.
  - Every button needs the phone unlocked; on the lock screen Android asks first.
  - When something failed, the notification says why and keeps its buttons if trying again can help. When the chat moved
    on meanwhile (you answered elsewhere, or a newer request came), it says so and nothing is sent.
  - The notification goes away when the turn moves on, also when you answered on another device.
- **Each chat is a conversation to Android,** with one picture, which says where it belongs: the first two letters of its
  project on a colour that is always the project's, a bot's own picture or emoji (its letters when it has none), or a grey
  speech bubble for a floating workspace. The bubble and the app icon's shortcuts have the same picture.

  | | Light | Dark |
  |---|---|---|
  | A conversation, closed | ![](screenshots/android-conversation-light.png) | ![](screenshots/android-conversation-dark.png) |
  | Open | ![](screenshots/android-conversation-open-light.png) | ![](screenshots/android-conversation-open-dark.png) |
  | Two projects and a bot | ![](screenshots/android-projects-light.png) | ![](screenshots/android-projects-dark.png) |
  | A project's conversations, and how many need you | ![](screenshots/android-group-light.png) | ![](screenshots/android-group-dark.png) |
  | The project open | ![](screenshots/android-group-open-light.png) | ![](screenshots/android-group-open-dark.png) |

  - Hold one to make it **Priority** (first in the list, its picture on the lock screen) or **Silent**. Android keeps that
    choice per conversation and per category, so one silenced under **Needs you** can still sound under **Failed**.
  - Two or more of one project fold under one summary that says how many need you; a tap on it opens the Inbox (the board, with the Inbox off). The bots
    of every machine are one group.
- **Bubbles:** the button at the corner of an open conversation turns it into a bubble: the chat itself, over any app,
  to read and answer as in the app. Android remembers it, and that chat's next notification arrives as a bubble.

  | Light | Dark |
  |---|---|
  | ![](screenshots/android-bubble-light.png) | ![](screenshots/android-bubble-dark.png) |

  - Settings › Notifications › **Bubbles** opens Android's choice for this app: all conversations, the ones you picked, or
    none. With none, or on a locked phone, it is a notification like the others.
  - When the turn moves on, a closed bubble goes away with its notification. An open one stays until you close it.
- **The live notification:** one that stays while any agent works or waits on you, and is gone otherwise: how many wait and
  how many work, the chat to open next (the Inbox's first under **Now** with the AI analysis on, else the one that has
  waited longest) and the time of the running turn you started last. A tap opens the Inbox, **Open next chat** that chat.
  With the Inbox off, who waits comes from the board and a tap opens it.

  | | Light | Dark |
  |---|---|---|
  | In the status bar (Android 16 QPR1 or newer) | ![](screenshots/android-live-chip-light.png) | ![](screenshots/android-live-chip-dark.png) |
  | Open | ![](screenshots/android-live-open-light.png) | ![](screenshots/android-live-open-dark.png) |
  | Closed (before that, a plain ongoing notification) | ![](screenshots/android-live-light.png) | ![](screenshots/android-live-dark.png) |

  - On by default: Android asks nothing for it. Its switch is in Settings › Notifications, and the Notifications switch
    above it turns off both.
  - *Working* counts every agent (of the profile, with **Only the current profile's projects**). *Waiting* counts the chats
    this phone notifies about, whatever is on under **Notify me when**.
  - Its numbers follow within seconds; on a day with many changes, or with the phone asleep on the table, within minutes.
    What needs you still notifies at once.
  - Swiped away, it stays away until nothing runs or waits, or you open the app. It goes by itself after 12 hours without
    news (the computer is off).
- **When the computer forgot this phone** (its list of phones was lost), the board and the Inbox say so and offer **Turn on
  again**.
- **Sharing into a chat:** in any app, Share › Orca Agents, or one of your chats straight from Android's share sheet: text,
  links, one or more images, any file. It goes to that chat's draft and waits there: **nothing is sent until you tap Send.**

  | Android's share sheet | Which chat (light) | (dark) | In the draft (light) | (dark) |
  |---|---|---|---|---|
  | ![](screenshots/android-share-sheet-light.png) | ![](screenshots/android-share-list-light.png) | ![](screenshots/android-share-list-dark.png) | ![](screenshots/android-share-draft-light.png) | ![](screenshots/android-share-draft-dark.png) |

  - **Your chats in the share sheet** are the ones you opened last and the ones that notified you (at first, the four most
    recent). Android orders them, by what you use, and shows a few. **Orca Agents** itself lists every chat that takes messages, on
    every machine, the most recent first, with a search over title, project and machine; a group's members are not there.
  - Text goes after what the field already says, with a page's title over its link; images and files join the
    attachments. Sharing again adds more. The draft survives closing the app, as any draft.
  - **Limits:** 20 files at a time, 20 MB each, 100,000 characters of text. What passes them is left out, and the app says so.
  - Without a connection the draft takes it all the same: each file waits on the phone, marked, with **Retry**, and goes up
    when the computer answers or the next time the app opens. Before the app has a computer, it says to connect first.
  - Back or ✕ on the list cancels the share.
  - **An image from the keyboard** (its clipboard, a sticker) is attached too.
- **New versions:** the board shows **A new version of the Android app is ready** when the computer has one; **Update**
  downloads it and Android asks before installing. Changes to the screens arrive by themselves, as in the browser.
- **A bot's app on the home screen:** **Pin to home screen** in [its ⋯ menu](bot-apps.md#using-it). It opens in a window of its own, with its own card in Recents.
  Samsung's Recents shows the bot's picture when the app was [built with it](../android/README.md#the-bots-icons), else the app's icon.
- **Not carried over:** what the browser kept: drafts, the saved board and chats, the Orca mobile ids and this phone's settings
  start empty.

### What works

- **Views:** List, Projects and Runs. Tree is left out on the phone (its indentation does not fit).
- **Header:** the profile picker, the machines chip (every machine's health; a tap picks one machine), the account usage button, Settings,
  and the filter pills, as on the desktop: Needs you, Running and Unread with their count, a divider, then Main, Recent with its
  period, Hide children, Hide bot homes and Hide idle. A pill that is on is filled. A long press on one says its name and what it
  does; on Recent it picks the period. **Hide bot homes** (off until you turn it on) leaves out each bot's Home Chat and nothing else: its
  other chats and its workers stay. The Bots tab still has it, also when it needs you.
- **Usage of each account:** the gauge beside Settings, on every tab, opens what is left of each account's plan limits over
  every computer, without opening a chat. One card per account, named as the chat's `/usage` names it, with the computers
  that use it (one that only has it saved says so), then each usage window as `/usage` draws it: the meter, the percent used
  and when it resets. An account in use on two computers is one card, with the newest reading. An API key says "Pay per use".
  Claude accounts always show; Codex and Antigravity ones when the computers already have their numbers.
  Under each card is how old its numbers are. Opening the sheet shows what the computers already have; **Refresh usage** makes
  them read their Claude accounts again (the others follow Orca's own pace). A computer that is offline, not paired, on an
  Orca that doesn't answer this, or with no account signed in is named at the end with the reason. An older
  Orca may not say which account the computer's own login is: that one shows as "System default", on a card of its own.

  | The button | The sheet (light) | (dark) | A computer offline | 320 px, pt-BR |
  |---|---|---|---|---|
  | ![](screenshots/phone-accounts-header-light.png) | ![](screenshots/phone-accounts-sheet-light.png) | ![](screenshots/phone-accounts-sheet-dark.png) | ![](screenshots/phone-accounts-offline-light.png) | ![](screenshots/phone-accounts-sheet-320-pt.png) |
- **In no profile:** while there is at least one profile, a small dashed folder marks a project or bot that is in none: on
  its cards, on a project's and a bot's header and on a Run's tasks. A tap opens the profiles with a switch each; a switch files it
  there at once, on every phone and in the computer's own app, and the mark goes. **Profiles** in a card's or workspace's **⋯** opens the same
  sheet, also to take it out. The profile picker ends with **No profile · N** while something is in none: it shows only
  that, and lists at the end what the view, pills, search or machine hide (**Not shown in this view**), so all N can be filed
  there. The Inbox, Tasks and **Only the current profile's projects** follow it like a profile.

  | The mark (light) | (dark) | Filing (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-no-profile-light.png) | ![](screenshots/phone-no-profile-dark.png) | ![](screenshots/phone-file-in-profile-light.png) | ![](screenshots/phone-file-in-profile-dark.png) |

  | 320 px, pt-BR | The picker | Filing |
  |---|---|---|
  | ![](screenshots/phone-no-profile-320-pt.png) | ![](screenshots/phone-profiles-320-pt.png) | ![](screenshots/phone-file-in-profile-320-pt.png) |
- **Rows in Projects and Runs:** the name on one line (an ellipsis when long), under it small count tokens (icon and
  number, 99+ above that; a screen reader reads the full phrase) and one short meta line: the machine's
  name, or "3 machines" when a project spans several, then the workspace count and time. Nothing in the PWA scrolls
  sideways: long names, branches and pull-request lists wrap or end in an ellipsis.
- **Sheets:** the ⋯ menus, the machines and profiles pickers, the close-merged confirmation and the chat's sheets
  share one look: the sheet's title (and, where it helps, a muted line with the workspace or machine), then its
  content in groups that stand out from the sheet's body. Pickers are one group of rows with a check on the current
  one; menus are rows with an icon each, a destructive action (Close worktree…) alone in a last red group.

  | A card's ⋯ (light) | (dark) | Profiles (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-card-menu-light.png) | ![](screenshots/phone-card-menu-dark.png) | ![](screenshots/phone-profiles-light.png) | ![](screenshots/phone-profiles-dark.png) |

  They drag down to close, from the grab handle at the top or from the body when it is scrolled to the top (fields, range inputs and
  horizontal scrollers never start a drag). Past 40% of its height, or with a fast flick, the sheet leaves; otherwise
  it snaps back. The backdrop tap, Escape and Android's back gesture close them as well.
- **Cards:** as on the board: status, title, time, the last message, Orca's suggested reply (↳), project and
  workspace, the machine, pull requests with checks and review, the state, children, parent and fork lines.
  A tap opens the chat (see The chat); **⋯** has Open chat, Open in Orca mobile, Reply…, Rename… (a chat's card),
  Mark workspace as read, Profiles and Copy Orca session id. A workspace's **⋯** has New chat when its machine is
  connected over OrcaLink.
- **Rename a chat:** **Rename…** in the card's **⋯** or in the open chat's opens a sheet with the current title,
  selected; Save or the keyboard's Enter renames it (one line, up to 200 characters; an empty or unchanged title sends
  nothing). The new title shows at once; when the computer refuses, the old one comes back with the reason. Where the
  computer can't rename (not paired over OrcaLink, or its Orca doesn't allow it), Rename… is off and says why. A
  terminal agent has no Rename.

  | A card's ⋯ | The sheet (dark) | 320 px, keyboard open | Where it can't |
  |---|---|---|---|
  | ![](screenshots/phone-rename-menu-light.png) | ![](screenshots/phone-rename-sheet-dark.png) | ![](screenshots/phone-rename-sheet-320-pt-dark.png) | ![](screenshots/phone-rename-off-light.png) |
- **Replies:** Reply opens the field inside the card, with Orca's suggestion (the ↳ line) filled in and selected when
  there is one; a tap on the ↳ line itself opens the chat like the rest of the card. Send sends it with `orca agent send` on the computer; the card then shows "Sent 14:32", or
  "Queued 14:32" while the chat is busy. A failed send keeps the text with the error. Nothing is sent without Send.
- **Close merged worktrees:** "Close N merged" above the cards, or **⋯ › Close worktree…** on a workspace, opens
  the same confirmation as the desktop, every ready worktree checked.
- **Live:** the board updates as agents change; pull down at the top to read every machine now. The connection
  closes 20 s after the app leaves the screen and comes back when it returns.
- **Per phone:** the open tab, the Inbox's chip and the folded groups of bots, the view, pills, search, machine, profile and
  open groups, the theme (System, Light, Dark) and the text size. Profiles, card elements and the machines come from the settings of the computer's own app: the phone adds or removes one project or bot in a
  profile; profiles are created, renamed and deleted there, and the rest is edited there.
- **Notifications:** see above.
- **Messages:** errors, and results the screen does not show (Copied, Saved), show for a few seconds under the header,
  never over the composer or a sheet's buttons. A swipe up or sideways dismisses one. Opening a chat says nothing.
- **Language:** the computer's (`LANG`), English or Portuguese.

## Maintaining it

### How it works

`agent-board-engine --serve <port>` (`engine/Sources/EngineKit/Serve.swift`) is the engine the Linux app runs, without
stdio: the same read cycle, OrcaLink links and Core rules. On a Mac it runs next to the Mac app, which has the same rules built in.
What differs by platform is behind `EnginePlatform` (`Platform.swift`, `PlatformMac.swift`): the folders, the settings it shares with the
computer's app and the keyring's name. The keyring itself is `CredentialStore` in `OrcaLink`.

- **HTTP on 127.0.0.1 only:** the PWA's files (`web/`, installed beside the engine), bot
  pictures (`/avatars/<hash>.png` for uploads, `/mascots/<id>.webp`) and `/strings.json` (the shared strings table in the computer's language).
- **Bot pictures:** Orca's `bots.list` gives a bot `avatar` (`mascot:<id>`, `upload:<version>`, an emoji or nothing), `avatarColor`
  (the mascot's tile) and `avatarOutfit` (read, not drawn). `BotInfo.boardAvatar` picks what to draw; a mascot goes out as its id,
  `tile` and `rim` (true on a dark tile), and each app draws `mac/resources/mascots/<id>.webp` over the tile, with `<id>-rim.webp` under it on
  a dark one. An id we have no picture of shows the initial. A message's sender carries no colour in Orca: the tile is the one its bot has on the
  board, else Orca's sky blue.

  | Bots on the board (light) | (dark) | In the `@` list (light) | (dark) |
  |---|---|---|---|
  | ![](screenshots/phone-bots-light.png) | ![](screenshots/phone-bots-dark.png) | ![](screenshots/phone-bots-mention-light.png) | ![](screenshots/phone-bots-mention-dark.png) |

- **The mascots' pictures** are Orca's (MIT, `mac/resources/mascots/ORCA-LICENSE.txt`), copied from its repository's `mobile/assets/bot-mascots/*.webp`
  and `src/shared/bot-mascots/*-rim.webp` and shipped with the apps. To refresh them, run this, make `MASCOT_IDS` (`Model.swift`) list the same ids, and
  raise `CACHE` in `web/sw.js`:

  ```sh
  d=$(mktemp -d) && git -C ~/orca/projects/orca archive upstream/main LICENSE mobile/assets/bot-mascots src/shared/bot-mascots | tar x -C "$d"
  cp "$d"/mobile/assets/bot-mascots/*.webp "$d"/src/shared/bot-mascots/*-rim.webp mac/resources/mascots/
  cp "$d"/LICENSE mac/resources/mascots/ORCA-LICENSE.txt && rm -r "$d"
  ```
- **WebSocket `/ws`:** the stdio protocol's messages (`engine/docs/engine-protocol.md`) and a subset of its intents:
  the board's view and pills, profiles.set, profiles.toggleMember, replies, mark read, close merged, refresh, and the Inbox's (`inbox` lines,
  `inbox.*` intents; [inbox.md](inbox.md#the-phone)), and the bots' apps (`app` lines, `app.*` intents; [bot-apps.md](bot-apps.md#how-it-works)). Never pairing, settings, creating, renaming or deleting profiles, renaming, opening on
  the computer or `quit`.
- **Each browser has its own view.** A browser starts with `client.hello` and its saved view; the engine computes
  the board for each browser and sends its view back as `client.view` after every change, which the browser keeps.
  Reply fields and the close dialog are the engine's, shared by every browser.
- **Cards carry `mobile`** (`machine`, `worktreeId`, `paneKey`, and `botId` for a bot's chats) in this mode, what
  Orca mobile's links need, and `chat: true` when the chat view can open them (a structured chat, its pane key
  `structured-agent-session-<session>:…`, on a machine connected over OrcaLink). Workspaces carry `newChat`.
- **The settings** are the computer's own app's: `~/.config/agent-board/settings.json` on Linux, the Mac app's preferences
  (`dev.hfps.agent-board`) on a Mac. This engine writes only the profiles (a project or bot filed from a phone, a folder that
  gained its Git remote). It reads them again before it writes, and within a second after the app saved; the app shows what the
  phone filed as soon as it is saved (the Mac app after 0.12.1; an older one at its next start).
- **The pairings** are the computer's own app's, from the Secret Service or the Keychain; the app and this engine hold their own
  OrcaLink connections with them at the same time. That is why the service starts with the session (Plasma's, or the Mac's
  login), where the keyring is unlocked. The Keychain gives a Mac's engine the app's pairings without asking when both are signed by the same
  Developer ID team: `mac/install-server.sh` signs the engine with the app's identifier. Otherwise macOS asks for access to the
  notification key and each pairing (**Always Allow**), again after each update, and the phone app starts once the first is answered. The engine never re-creates those items; only the app does.
- **Logs:** `serve.log` (its own, as `engine.log` is the Linux app's), and on Linux the journal ([where](#setup-on-the-computer)).
  Never tokens, pairing codes, access links or the owner's login.

### Notifications (Web Push)

For browsers and the web app they install (the Android app has [its own](#the-android-app-1)). Standard Web Push: no Firebase project or other account. Chrome's push service delivers; the engine signs and
encrypts each message itself.

- **Protocol** (`mac/Sources/AgentBoardLink/WebPush.swift`, shared, CryptoKit on the Mac and swift-crypto on
  Linux): VAPID (RFC 8292, an ES256 JWT, `sub` the project's page) and the `aes128gcm` payload encryption
  (RFC 8291 over RFC 8188, one record). Tested with RFC 8291's own example.
- **What notifies** (`mac/Sources/AgentBoardCore/PushNotes.swift`): `PushWatch` remembers each card's kind (needs you,
  finished, failed or none) between snapshots and gives one note per card that enters a kind. The first snapshot
  only sets the baseline, so starting the engine never notifies; a card missing from a read (a machine that did not
  answer) keeps its kind.
- **Engine** (`engine/Sources/EngineKit/Push.swift`): each snapshot goes to `PushCenter`, which sends each
  note to every subscription whose prefs want its kind: `TTL` 6 hours, `Urgency: high` for needs you, `Topic` per card.
  Sends run in their own tasks through `URLSession` (10 s per request, 20 s in all) and never hold the board's loop.
  A 404 or 410 from the push service drops that subscription.
- **Silencing** (`engine/Sources/EngineKit/Silence.swift`, `web/silence.js`): `silence.json` in the config folder holds the
  end of a timed silence, the periods (minutes of the day, days, time zone) and whether a silence is being held, so an end
  that passes while the engine is down still gives its summary, at the first read of the board. The engine looks at the
  clock and the file each second and at each read. `PushCenter` holds the notes back before Web Push and Android part ways.
  The browsers get a `silence` line (`{end, periods}`: `end` in ms, null when nothing is silenced, 0 when it goes on past
  a week) and send `silence.start` (`{minutes}` or `{until}`), `silence.stop`, `silence.addPeriod` (`{from, to, days, zone}`),
  `silence.setPeriod` (`{period, on}`) and `silence.deletePeriod` (`{period}`). The log says when it starts and ends, and how
  many were held back.
- **The key:** made once and kept in the Secret Service or the Keychain (service `dev.hfps.agent-board.push`, account `vapid`, label
  "Orca Agents phone notifications (Web Push key)"), never in a file. Without it the board works and
  the routes answer 503.
- **Subscriptions:** `push-subscriptions.json` in the config folder (mode 0600): each phone's endpoint, its public
  key and auth secret, and its prefs. A file, because the subscriptions change from the phone and only grant sending
  with the key above; the key is the secret.
- **Routes** (same access as the files, and a POST only from the board's own page, as the WebSocket):
  `GET /push/key` (the public key), `POST /push/subscribe` (`{subscription, prefs}`, again to change the prefs),
  `POST /push/unsubscribe` and `POST /push/test` (`{endpoint}`).
- **The PWA:** `push.js` (Settings › Notifications, subscribing) and `push-sw.js` (loaded by
  `sw.js`: `push` shows the notification with tag `card:<id>`, `notificationclick` focuses an open window and
  sends it to `#chat=<id>`, or opens one; a notice with an https `url` opens that link). The app sends its subscription again at each start, so the engine's copy
  stays current.
- **From the command line:** `agent-board-engine --push-notice --title <t> --body <b> [--url <https url>]` sends one
  push to every subscribed phone (the Android app's too), whatever its prefs, with the same key and subscriptions file, then exits (no board
  starts; it can run next to the service). The payload is `{title, body, kind: "notice", url}`, `url` only when it is
  an https link. A tap opens `url` when there is one, else the app. Exit 0 when at least one push service took it, 1
  when none did, 2 for bad arguments, no subscribed phone or no key. While notifications are silenced it sends nothing, says so and exits 0. The daily orca-watch run uses it.
- **Logs** name a subscription by a short hash of its endpoint. Never endpoints, keys or message text.
- `--demo` uses a throwaway key and subscriptions file: never the keyring or the real phones.

### The Android app

A Capacitor 9 shell (`android/`, Kotlin) whose WebView loads the pages from the computer (`server.url`, the address the
first run asked for and checked at `/strings.json`). The pages find it through its plugin (`web/shell.js`,
`window.Capacitor.Plugins.OrcaShell`); in a browser nothing changes. Links to other sites and to Orca mobile open
outside, a cited file's download goes through Android's download manager, Back walks the page's history and then leaves the app.

**From the engine to the phone** (`engine/Sources/EngineKit/Android.swift`, `FCM.swift`)

- `PushCenter` gives `AndroidCenter` the notes it makes for Web Push, filtered by each phone's prefs in the same way.
- Before it sends a *needs you* note, the engine reads the chat's newest page once (5 s at most; without an answer the
  note goes without buttons) and decides the buttons from what is pending there.
- The message is encrypted for the phone as Web Push does it (RFC 8291, `WebPushCrypto`): the phone's P-256 key was made
  in the Android Keystore and stays there. Firebase's HTTP v1 API gets the app's installation ID and one `data` field of
  ciphertext, for 6 hours, at high priority for what needs you. Google sees that a message goes to the phone, when, and
  its size.
- The token for Firebase comes from a service account (an RS256 JWT, `CryptoExtras`), kept until it expires. A 404
  `UNREGISTERED` drops the phone.
- Each note also says where the chat belongs (`AndroidCenter.about`): `project` and `group` (a hash of the project's key),
  `floating` for a chat of no project, `bot` (its name) with `img` (a file under `/avatars/`), `mascot` (with
  `tile` and `rim`; the app has the pictures) or `emoji` for its own picture, and `chat`: whether a bubble can open it.
- The engine remembers each phone's open notifications (ids and the chat's position, no text). When a turn moves on (its
  Inbox row answered, archived or on a newer turn end; else, or with the Inbox off, its card out of that state), it sends `{clear: <card id>}`. When a card
  stays *needs you* with another prompt, a new notification replaces the old one.

**The live notification** (`AndroidLive.swift`)

- The state (`AndroidLive.now`) comes from the board's last read, the Inbox and its plan: `{live: {working, waiting, top: {id, title,
  chat}, since, turn}}`, or `{live: {}}` to take it away. The phone runs the clock from `since`.
- `since` is the running turn's `startedAt`, read from the chat's newest page once per turn. It counts only when the
  person opened the turn (the message that did has no `from`) and the workspace has no parent. A chat that can't be read
  (a CLI machine) counts from when the engine saw it start.
- **When a message goes out:** 5 s after something changed, if the numbers, the next chat or `since` differ from what the
  phone last got. Never on a schedule, always at normal priority, so a phone in deep doze gets it when it wakes.
- **The rate:** 15 messages in a burst, then one every 3 minutes, per phone; a change past that waits for its turn and only
  the newest state goes. The message has a `collapse_key`, so a phone that is away gets one, not a pile (above 100 waiting
  messages Firebase drops them all, the ones that need you too). Firebase allows collapsible messages a burst of 20 and a
  refill of one every 3 minutes per app and phone ([Throttling and quotas](https://firebase.google.com/docs/cloud-messaging/throttling-and-quotas)).
- While notifications are silenced the state is empty: the notification goes at once, whatever the rate, and comes back at the end.
- An app that opens says `live: true` in `/android/update` and gets the state again. One that never says it (an older
  version) gets none.
- The app asks Android to promote it (`setRequestPromotedOngoing`; the permission `POST_PROMOTED_NOTIFICATIONS` is granted at
  install). A Live Update allows no layout of its own and no conversation style, so it is plain text with one action.

**On the phone** (`Notes.kt`, `Chat.kt`, `BubbleActivity.kt`, `BotActivity.kt`, `BotWindow.kt`)

- A conversation is a `MessagingStyle` notification with a long-lived shortcut named after the card. The shortcut is never
  removed, only at a change of computer: Android keeps the person's choices by it. It also puts the last chats under a
  long press on the app's icon.
- It is a conversation between two: the chat is the person who speaks, named by its title. Android draws one
  picture for that; with a conversation title or a second speaker it draws the speaker's again beside the words. So a
  button's result is a bold first line of the same message.
- The picture (`Chat.picture`) is drawn on the phone. The colour is one of ten, picked by `group` alone, so it needs no list and
  never changes; two projects may share one, and then their letters tell them apart.
- A bot's picture is fetched once from `/avatars/` over Tailscale and kept. The notification goes up at once with the
  bot's letters, and again without a sound when the picture came.
- The summary of a project is the app's own count of what it shows.
- A bot's window is `BotWindow`: the same pages at `/?bot=<bot>`, in a task per bot (`documentLaunchMode="intoExisting"`, the bot in the intent's data).
  - The page (`botWindow` in `shell.js`) puts the bot's app first in its history, with no tabs under it. Its own back arrow asks the app (`back {steps}`), which past the
    first screen goes to the home screen; the phone's Back does the same. `window {name, …picture}` names the card in Recents.
  - **Its icon:** One UI's Recents ignores the picture an app gives at run time and draws the icon of the component the window was started with. So
    the build adds an `activity-alias` of `BotWindow` per bot, `BotWindow_<hash of the bot's id>_<its picture>`, with the picture as an adaptive icon
    (`android/scripts/icons.mjs`, from the `bots` of the engine's state). A window that has its icon gives Android only the name; one without it, the picture too.
  - Home screen icons and notifications name `BotActivity`, never an alias, because an alias is gone when a later build has another picture. It has no
    screen: it picks the alias (the picture the page last told, else the build's; the plain `BotWindow` when there is none), closes that bot's
    window when it has another icon, and starts or brings back the right one.
  - Android would keep a card whose alias an update took away, and a tap on it does nothing: `UpdateReceiver` removes it.
  - Its icon only brings an open window back; a notification also takes it to `#chat=app:<bot>`. An icon pinned before these windows names
    `MainActivity`, which opens the bot's and corrects the icon, the first time it is tapped.
  - Another computer closes these windows (`BotWindow.closeAll`). A share never goes to one.
- A bubble is `BubbleActivity`: the same pages in a task of its own for each chat. Removing its notification would close it, so
  while it is open a `clear` only takes the buttons away, and closing it removes the notification.

**Sharing into a chat** (`ShareActivity.kt`, `Shares.kt`, `ShellWebView.kt`; `web/share.js`, `chat.js` `addToDraft`)

- `ShareActivity` takes `SEND` and `SEND_MULTIPLE`, copies the content to the app's own storage while the other app's
  permission to read it lasts (that activity's life), and opens the page at `#share`. It has a task of its own per share:
  in the app's task, Android would only bring that to the front. A copy that takes a while (a photo from the cloud) shows a
  small progress box.
- The page asks the plugin for what waits (`shares`), and reads each file at `/_share/<id>/<n>` on its own origin: the app
  answers in `shouldInterceptRequest`, and the request never reaches the computer. The file then goes up through
  `POST /chat/upload`, as one picked with +.
- **Neither lost nor twice:** the app keeps a share until the page says the draft has it (`shareDone`), 10 s after, because
  the browser writes its storage to disk within seconds. `ab.landed`, in the same storage as the drafts, says what already
  landed, so a phone that dies in between shows it once.
- **What other apps hand over is not trusted.** Only `content:` addresses of other apps are read (a `file:` path or the app's
  own provider would make it read its private files); the copy stops at 20 MB whatever size was claimed; a name loses its
  path, its control and direction characters and what passes 120 characters; shared text loses hidden characters, as pasted text
  does. A chat named by the share sheet is checked against `chat.targets`: one that is gone or takes no messages gives the
  list. No text, name or content is logged.
- The direct targets are the conversations' own shortcuts (`Chat.publish`) with the category of `res/xml/shortcuts.xml`; only a chat
  whose `about` has `takes` gets it. The page publishes one for each chat it opens (`suggest`).
- **The keyboard's images:** a WebView gives the page a `paste` event for the clipboard, and tells keyboards that its fields
  take no images. `ShellWebView` says they do, and hands what comes to the page as a share for the chat on screen.
- **An image out of a chat** (`ShellPlugin.kt`): the page hands the bytes it shows to the app, `saveImage {name, type, data}` to Downloads and
  `copyImage {data}` to the clipboard (a PNG in the app's cache behind its `FileProvider`; only the last one is kept). Android's WebView can do neither: it
  hands a `blob:` download to the app as an address nothing outside the page can read, and its `navigator.clipboard.write` of an image
  says it worked and leaves the clipboard empty (seen in WebView 133).
- The app and a bubble may show the same chat: each follows the draft the other writes (the `storage` event). A bubble's
  page takes no shares.

**From the phone to the engine**

- `POST /android/register` (`{fid, p256dh, auth, prefs}`) answers with the phone's id and a random 32-byte secret, once.
  The app imports it into the Android Keystore as a key that can only sign, and keeps no other copy.
- `POST /android/update` (prefs, a new installation ID), `/android/unregister`, `/android/test` and `/android/action`
  (`{note, action: reply|goAhead|approve|deny, text?}`) must be signed: `X-Orca-Device`, `X-Orca-Time` and
  `X-Orca-Signature`, an HMAC-SHA256 over the path, the time and the body. More than 5 minutes off the computer's clock,
  another secret or an unknown phone is a 403 with an `error`, and the app then shows that the computer forgot it.
- All of them also need the owner's Tailscale login and the page's own origin, as every other write.
- **An action names a notification, never a chat.** It must be one the engine sent to that phone, with that button. The engine
  reads the chat again and compares: the same journal, the same pending prompt and revision, or without a prompt the
  same last message and no running turn. Anything else is a 409 and nothing is sent, so an old Approve can't reach a newer request. The
  options Approve and Deny pick (`allow_once`, `reject_once`) were fixed when the notification was made. The same action
  sent twice, after a lost answer, runs once.
- **Approve needs the whole command in the message** (`runs`, `AndroidCenter.fit`). When it does not fit in the 2900 bytes
  after everything else, the message has its start and "…", the notification is kept without Approve, and the engine refuses
  one that names it. The same goes for a command Orca already cut (it ends in "…" or `[Orca: output truncated…]`), one with
  invisible or reordering characters, and an approval that doesn't say what it runs.
- The app measures the text too (`Notes.shown`): Android clips a long conversation after about 9 lines, fewer with a larger font. What
  does not fit on this screen, at its font size, is cut with "…" and has no Approve.
- A reply and Go ahead go out through the chat's own send, which refuses a group member's chat.

**The app offers its updates:** `GET /android/app.json` (`{versionCode, versionName}`) and `/android/orca-agents.apk`, from
the `android` folder beside the installed web app (`linux/install.sh` and `mac/install-server.sh` copy them from `android/dist`). The app checks that the file is
a newer version of itself; Android installs it only when it is signed with the same key.

**Never logged:** secrets, installation IDs, access tokens, titles, text, shared content and its names, and the computer's address. The engine names a phone by a
short hash. `--demo` keeps its phones in a temporary file and never opens the keyring.

### The chat

The engine holds each open chat's stream on the chat's host, over the OrcaLink connection it already has (the same
paired-device channel Orca's own phone app uses), and forwards it to the browser that opened it.

- **Protocol** (`mac/Sources/OrcaLink/AgentSession.swift`, shared with the Mac): typed calls for
  `agentSession.subscribe`/`unsubscribe`, `history`, `send`, `cancel`, `queuedMessageDelete`, `queuedMessageSend`, `queuedMessagesSendAll`, `respondToApproval`,
  `respondToQuestion`, `item`, `commands`, `options`, `setOption`, `create`, `agents`, `accountUsage`,
  `cancelUsageLimitContinue`, `resumeUsageLimitContinue`, `readVisual`, the `@` list's `bots.list`, `bots.roster`,
  `bots.chats` and `files.searchPaths`,
  `readVisualImage` and `agentSessionAttachment.upload*`/`read`, and the models a chat view draws (`ChatItem`,
  `ChatPage`, `ChatFrame`, `ChatEdit`, `ChatOptions`, and `ChatFrom` for a message another agent sent). `ChatOptions` carries the current model's effort levels (its
  `efforts` and `chatEfforts`, weakest first) and the effort in use (the chat's pick, else what the agent reports,
  else the model's default); `chat.setOption {optionKey: "effort"}` changes it. Once the chat takes a `model` or
  `effort`, the engine tells the host with `settings.mutateNativeChatSessionOptions {type: "apply-picks", agent,
  sessionId, picks: [{modelId, optionId, value}]}` (an effort under the chat's current model); an older host refuses it
  and nothing changes. Orca answers an idle chat's `send` only once its agent took the message, and holds it for up to 120 s
  while the agent starts; the engine waits 130 s. Writes carry Orca's mutation envelope: an operation id
  (`<ms>-<32 hex>`), the fence the stream last gave, and the payload's fingerprint (sha256 of `{method, sessionId,
  fields}` with sorted keys, as JavaScript's `JSON.stringify` writes it). Tests run on frames captured from a real
  host (`mac/Tests/OrcaLinkTests/Fixtures`).
- **Capabilities, never versions:** the chat opens only where the host advertises `agent-session.structured.v1`.
  Queueing (`agent-session.queued-messages.v2`), Send all (`agent-session.queue-batch.v1`: the queue's
  `batchRevision` and `batchBlock` ride on its first card; joining a running turn, `liveTurnId` from the turn row's
  `turnId`, needs `agent-session.queue-batch-live.v1`), attachments (`agent-session.attachments.phone.v1`), full items,
  commands, permission modes, structured answers (`agent-session.question-answers.v1`) and `/usage`
  (`agent-session.account-usage.phone.v1`, with the chat's options reporting `accountUsage`) each follow their own
  capability, as do the usage limit's status stream (`agent-session.usage-limit-auto-continue.v1`), its switch
  (`….phone-cancel.v1` to turn it off, `….phone-resume.v1` to turn it back on) and Continue naming its turn
  (`agent-session.send-usage-limit-continuation.v1`; without it, Continue is a plain message); the reply's live text needs `agent-session.live-text-viewer.v1` (the stream says it is a shown viewer)
  and `agent-session.text-append.v1` (it takes a growing reply as only its new text; `ChatAppends` makes the items whole
  again, and a gap ends the stream, which opens again): with one of them missing a reply grows only as it is saved, seconds apart. The suggested reply needs `agent-session.prompt-suggestions.v1`: the open
  chat's stream asks for it (`promptSuggestion` on its frames, parsed by the board's `SuggestionFrame`), and the engine
  puts the current one on every `chat.frame` page and batch (`null` for none; absent where the host doesn't offer
  it). It also tells the board, so the card keeps it after the chat is read. Visuals have no capability: a host without them answers an error and the
  frame stays empty. A missing chat opens Orca mobile.
- **One stream per open chat:** `chat.open` subscribes; `chat.close` or the browser leaving (20 s after the app is
  hidden) unsubscribes that stream only. Every `agentSession.unsubscribe` the engine sends names its own subscription
  id: without one the host ends every stream of that chat on the connection, so the suggestion reader dropping a chat
  would end the phone's open view of it. Back on screen, the app opens it again.
- **A stream the host ends opens again by itself:** the engine subscribes again after 1, 2, 4 and 8 s (the tries
  start over after a stream that lived 30 s), and the browser shows a quiet "Reconnecting…" line meanwhile. The new
  stream's first page, plus the `agentSession.history` pages between it and the newest item the browser has (up to 5),
  goes to the browser as one batch, merged by item id. When history doesn't reach what the browser has, the page goes
  whole and the chat starts over from it. Only when every try fails does the browser get `ended`: the red banner with
  Try again and Open in Orca mobile, over the chat that stays on screen. The log names why each stream ended (the
  host's end frame, the stream closing, or an error code) and the session's first 8 characters.
- **WebSocket messages** (each with an `id`, answered by a `reply`): `chat.open {key}` (the card id; the header and
  its capabilities), `chat.close`, `chat.older {key, cursor}`, `chat.send {key, text, images, files}`, `chat.cancel`,
  `chat.queue.delete {messageId}`, `chat.queue.send {messageId}`, `chat.queue.sendAll {revision, messageIds, liveTurnId?}`, `chat.approve {itemId, rev, optionId, feedback?}`, `chat.answer {itemId, rev, answers}`,
  `chat.autoContinue {turnItemId, resetsAt, on}`, `chat.send {…, continuing}` (the usage-limited turn Continue continues), `chat.send {…, steer}` (a decline's words: sent without `queue-if-active`, so they join the running turn),
  `chat.item {itemId}`, `chat.commands`, `chat.options`, `chat.setOption {optionKey, value}`, `chat.usage` (`/usage`:
  `{status, reason, provider, account, windows: [{label, usedPercent, resetsAt}], state, error, payPerUse}`),
  `chat.create {workspaceId}`, `chat.targets` (no key: every chat that opens on the phone and takes messages, newest first:
  `{chats: [{id, title, place, machine, status, time, avatar, about}], loaded}`), `chat.files {key, paths}` (`{files: [{path, exists, kind, size, name, token}]}`) and
  the `@` list's (below) `chat.mentions`, `chat.mentionPeers`, `chat.mentionChats {botId}` and `chat.mentionFiles {query}`.
  `chat.open` may name the item ids the browser already shows (`known`: its saved copy,
  or what it had before the connection dropped); the stream's first page then joins them as a reconnect does (the
  page plus the history in between as one batch, or the whole page when history doesn't reach them) and the journal
  `epoch` they belong to. That batch is `whole`: rows the browser has past its first item that aren't in it are gone. Frames come as `chat.frame {key, page}` (replace) or `{key, items, removed, queued,
  working}` (update), `{key, reconnecting}` (the stream ended and is opening again) and `{key, ended}` (every try
  failed), plus `{key, compacting, retry}` and `{key, limit}` (below) when they change.
- **Edit and resend** (Orca mobile's Edit, #59602 and #57132): `chat.rewindCheck {itemId}` (`{reason}`, `null` when the
  files can go back; `agentSession.rewindCheckpoint`) and `chat.rewind {itemId, epoch, restoreFiles?}` (`{refused,
  filesRestored, filesRollbackIncomplete}`; `agentSession.rewind`), gated on `agent-session.rewind.phone.v1` and, for the
  files, `agent-session.rewind-files.v1`, plus the chat's own `options.rewind`. A refusal is Orca's `rewindReason`, worded in
  the phone's language by lib.js `rewindWords()`; a reply that never came is `outcome-unknown`. A page's items say which
  messages may go (`rewindable`, a turn's `opener`, `rewindFloor` on a `/clear` or a fork's boundary) and lib.js
  `rewindTargets()` and `rewindBlock()` decide. A rewind starts a new journal epoch and the host sends every stream a `reset`
  page; after a `/clear` it keeps the epoch and removes the rows. A phone that was away names its saved `epoch` on
  `chat.open`: another epoch gets the whole page, the same one a `whole` batch. Until the host's copy no longer has the
  message (120 s at most) the phone sends nothing into the chat.
- **Steps, approvals with words, usage limits, compaction** (Orca mobile 0.0.65–0.0.78): `ChatItem` carries what they
  need. A tool call has `description` (its `input.description`, unless it reads as shell: Orca's test) and `endedAs`
  (`interrupted`: a stop cut it short, no failure); a turn its `outcome`; lib.js `turnSummary()` counts a settled
  turn's calls by Orca's tool categories (files edited by path first) and `failureLine()` picks a failed call's error
  line. A Claude edit's `edits` come from its result's `editPatch` (`{filePath, hunks, cut: {added, removed}}`, the diff against the
  real file; `cut` counts it whole when rows were left out), else from the call's input. An approval has `subject` (`plan`, with `plan` and `planFile`; `url`, with `url` and `urlFinished`, set once the
  subject has `completedAt`), `declineFeedback` and the answer's `feedback`;
  the words go in `respondToApproval`'s `feedback` (trimmed, at most 16,384 characters), part of the fingerprint
  fields as written, since the host hashes them verbatim. A status item has `limit {window, resetsAt}` (a
  `usageLimitReached` failure), `compaction {before, after, idle}` (`presentation: compaction`; `failed, detail` for
  a `compactionFailed` one, whose `detail` is `{text, audience}`: a `log` is not shown) or `sentFiles [{name, path}]` (Orca's
  `bot-sent-files.v1` frame; `text` is then the words alone). A `reasoning` message whose blocks all have `presentation:
  narration` is Claude speaking to the person between its steps (`narration`): `chatRows()` draws it as a reply while the
  turn runs, and it folds once the turn has its answer. The limit the person can act on is the latest root turn whose verdict is a failure and
  that holds a limit, with nothing sent since (lib.js `usageLimitCut()`, Orca's rule). What the host does about it is
  only on `agentSession.subscribeStatus` (`usageLimitContinue {turnItemId, resetsAt, continueAt, limitedAccount,
  state}`, `usageLimitSwitch {turnItemId}`): the first time an open chat shows a limit on a host that advertises the
  automatic continue, the engine opens one status stream on that connection (`ChatLimit` reads it) and keeps it while
  the connection lives, since the host can't end one status stream alone; each open chat gets what it says of its
  session as `chat.frame {key, limit}` (`null` for nothing). Its state counts only for the cut it names (same turn,
  same reset). The switch calls `cancelUsageLimitContinue`/`resumeUsageLimitContinue {sessionId, turnItemId,
  resetsAt}` (no envelope); the switch waits for the stream to say the change, 5 s at most. The frame's `activity`
  with Orca's "Compacting the conversation" is `compacting` (`ChatActivity`), the running row.
- **Retries and switch dividers** (Orca mobile 0.0.81): the frame's `activity.retry` (`{kind, httpStatus, attempt,
  maxAttempts, retryAt}`, `kind` one of `rate_limited`, `server_error`, `connection_error`, `temporary_error`) is
  `ChatRetry`, sent as `chat.frame {key, compacting, retry}` (`null` for none) when it changes, after the frame's items;
  lib.js `retryLabel()` words it with the countdown to `retryAt` (host clock). A status item with `presentation`
  `harness-switched` or `model-switched` carries `switched` (`ChatSwitch`: `fromAgent`, `toAgent`, the models and their
  labels, and `changedBy`'s `via` and `at`); lib.js `switchLabel()` names each end by its label, else the model id in
  Orca's words for an unlisted model (`modelLabel()`), else the agent, and an older row (no `at`, two agents) by agent.
- **Plan cards, tool output, queue refusals** (Orca mobile 0.0.81): a status item with `presentation: plan-document`
  carries its Markdown in `plan`, drawn as Orca's Plan card; lib.js `planChecklist()` reads a plan of `- [x]`, `- [~]`,
  `- [ ]` lines only as steps (Orca's `planDocumentChecklist`), each step's text inline Markdown. lib.js
  `toolOutputText()` leaves CSI and short escape sequences out of a step's output and its error line, as Orca's
  `nativeChatToolOutputText`. A Send now or Send all the host refuses with `agent_session_operation_invalid` and one of
  Orca's queue reasons (Codex can't steer a message whose model, effort or tier differ from the running turn's) shows
  that reason in the phone's language (lib.js `queueRefusal()`). Model and effort choices wrap in the sheet.
- **Reading a reply as it comes** (Orca mobile 0.0.82): chat.js `pinSent()`, `fitRoom()` and `followPin()` hold a sent message
  under the top of the view (`.room` is the space under it); lib.js `withoutForming()` holds back a growing reply's raw end,
  `closeOpen()` closes the bold, code or link its last line leaves open
  and `withoutCards()` drops Codex's `display_automation` cards as items come in. A status item's `notice`
  (`configuration`, `deprecation`, `sessionContinued`, `sessionNotRestored`) comes from its `providerFrame` or `failure` kind
  and is worded by lib.js `noticeLabel()`. `ChatItem.commandLine` cuts a command to what it runs.
- **Answers, Orca's queued sends, rewinds** (Orca mobile 0.0.84): chat.js `typing` keeps each chat's half-given answers and
  decline notes, saved in `ab.chat-typed` as they are typed (`keepTyped()`: pending requests only, 30 days, the newest 50 chats). A queued message whose `body.origin` is Orca's own
  is `ChatQueued.orca`, its text only the automation or workspace it names. In a turn a person's message was steered into,
  the first reply after it stays out of the steps (lib.js `chatRows()`). `agentSession.rewind`'s `filesPartlyRestored
  {folder, backupDir}` names what a restore left half done. A `/usage` window whose reset passed reads 0% (lib.js
  `usageNow()`). The `@` list's files are asked again after 30 s.
- **The queue at a limit, silent answers, citations** (Orca mobile 0.0.85, #85992, #84392, #49658, #86464): a queued message's `limitHeld`
  and the limit's `continueAt` (`switchResetAt` for the switch's time) decide lib.js `limitHolds()`, `limitCard()` and `limitNext()`, the
  card's next redraw. **Delete all** sends one `chat.queue.delete` per message it counted. `silentReply()` reads the `NO_REPLY` marker and
  `citation()` a Codex citation. `chat.options` carries `turnDiffs: false` where the host's `settings.get` says `nativeChatTurnDiffSummary` is off;
  a host that leaves it out or refuses shows the card. A sent message the host queues instead lets go of the view (`followPin()`), and
  a transcript too short to scroll asks for older pages itself, four at most, then when pulled.
- **Turns on older pages, replies a helper's answer splits, alerts** (Orca mobile 0.0.86, #42496, #67154, #91376, #87422, #89549, #88632,
  #90547, #91511, #88909): a frame's `latestTurn` goes to the browser as `turn` when it changes (`ChatHead.turn`), and lib.js `chatItems()` adds that record
  while the chat holds rows of the turn but not the record itself. `cutNeedsOlder()` asks for older pages, five at most, when an empty wake turn follows
  a usage limit whose turn began before the first page. A status item's `replyEnd` is Orca's `reply-boundary` marker, and an event saved only
  under its provider's name (`claude · …`) has no text. `ChatQueued.held` is a queued message that waits for you. **`chat.read {key}`** tells the chat's
  host it was read up to the last frame's cursor (`agentSession.acknowledgeAttention`, gated on `agent-session.attention-ack.phone.v1`), which
  withdraws the alerts Orca sent for it: chat.js `noteRead()` sends it once per turn's end or prompt, with the latest in view and the page on screen.
  `filesKept` on a rewind says that files of unknown age were left in place.
- **Ultracode, safety stops, line ranges** (Orca mobile 0.0.88, #91525, #93149, #93971, #94488, #91714, #93809, #90052, #93512, #93032, #93046, #94100,
  #94527, #92425): `ChatOptions.ultracode` is set where the chat's model row says `ultracodeAtAnyLevel`; the level list then leaves `ultracode` out, a chat
  saved with it as its level reads Extra high with the switch on, and the switch is `chat.setOption {optionKey: "ultracode", value: "true"|"false"}`, a
  boolean pick for the host. A status item's `safetyStop` is a `providerSafetyStopped` failure, worded by chat.js. lib.js `inline()` reads a code
  span or a picked bot, whichever opens first, so a backtick in a bot's name opens no code. A typed import path (`@/components/…`, Orca's list of folder names) is words, not an attachment. An agent
  added on the computer (`custom-my-agent`) goes by its id's words (`agentName()`).
- **The queue behind a turn that fails, visuals in the steps, commands in sent messages** (Orca mobile 0.0.90, #101939, #101556, #102487, #101877, #94338, #94350):
  `chat.send {behind: true}` is a message drawn as waiting; it goes to the host as `writtenBehindTurn`, in the fingerprint too, only where
  `agent-session.send-behind-turn.v1` is advertised, as older hosts refuse the field. chat.js `proseHtml()` draws the agent's words with their visuals, in a reply and in the
  steps (`still`: a running turn's row is drawn every second, where a frame would never load). lib.js `leadingCommand()` finds what a sent message opens with. With
  `agent-cli-update.chat.v1` an open Claude chat uses an updated Claude Code from its next message.
- **Taps on what just came, the answering model, large images** (Orca mobile after 0.0.89, #98758, #99178, #99549, #98427, #98235, #98464, #94355, #97831,
  #100535, #99679, #98508, #98752): chat.js `settle()` wraps each drawing and notes which of the `AIMED` buttons are new or moved by more than 32 px; `cameUnder()`
  drops a finger's click on one (a mouse or a key always counts), and shell.js `stepBack()` takes one step in 0.4 s. `chat.options` has `answering`, from the
  host's `current.answeringModel` or `fallbackModel`, read again when a turn ends or the chat switches model. lib.js `chatRows()` gives a `failed` row (`of`: the
  steps it is among; hidden while they are open) and drops a `startFailed` item (`orca:start-failure:…`) with a turn, a clear or another one after it.
  `chat.frame {pickLost, pickUnsure}`: the host never answered whether it saved the pick. An image a host refuses with `file_too_large` is read in parts of
  256 KiB of one version of the file, 20 MB at most (`ChatImages.parts`): a stored one with `agentSessionAttachment.readTextChunk`, where
  `native-chat.text-attachment-read.v1` is advertised, any other with `files.readChatImage {range}`, which an older host refuses as before. A GitHub alert's
  first line (`> [!NOTE]`) is no title and no row's words.
- **Hooks, a CLI too old, people's names** (Orca mobile 0.0.89, #95108, #89131, #89282, #97791, #97284, #97248, #97580, #96708, #97924, #95591, #93832, #96929,
  #97229, #95431, #97469, #95150, #95039, #97669): a status item with `presentation: hook-sent-back` is `notice: hook`, its text the hook's words, and ends the reply
  before it (`replyEnd`), as Codex's own `reply-boundary` marker does. `chat.cli {key}` and `chat.cliUpdate {key}` are the host's `agentCliUpdate.check` and `run`
  for the chat's agent, gated on `agent-cli-update.mobile.v1` (`ChatCli`; `cliTooOld` on the refused model's item; lib.js `cliNeeds()`, `cliRuns()`); the engine answers
  an update once it ended. A page's `askers` and a message's `asker` name the people a tag stands for (lib.js `chatPeople()`). A visual's image is asked for by its
  name with the HTML escapes read (`ChatRoutes.attributeValue`). `options.rewind.inheritedThrough` is the last row that came along from another computer: none up to
  it offers Edit. `chat.frame {key, pickLost}`: the host took a model or effort for the chat and could not save it for new ones. A draft, a message saved for later and one in flight
  carry `skill`, the skill picked to lead them, so `interactionCommand()` leaves it alone. chat.js `unsent` holds the messages on their way of the chats that are not open. A mail's payload
  that only Orca reads is left out (`ChatMail.orcasOwn`), and Codex's tagged answers read as quotes. `web/glide.js` gives a tap beside a list that still glides
  the click Chromium spends on stopping the glide.
- **HTTP routes,** behind the same login check, refusing requests another site starts (`Sec-Fetch-Site`):
  `POST /chat/upload?key=&name=` (at most 20 MB, only from the board's own page; stored on the chat's host, an image
  goes in the message as an image, any other file as `@<path>`), `GET /chat/visual?key=&file=&dark=` (the visual's
  HTML for an `<iframe sandbox="allow-scripts">`, with `sandbox` in its own CSP too; its local images inlined, and
  then no outside origins, as Orca's own visuals; `localStorage` and `sessionStorage` last while it is open) and `GET /chat/image?key=&path=[&copy=]` (an attached image or one a step showed, `copy` in its place when the file can't be read: from the
  attachment store with `agentSessionAttachment.read`, any other path with `files.readChatImage {worktree, path}`
  under the host's chat-image rule, as Orca mobile reads them; two reads at a time, an image type from a fixed list
  (no SVG), `no-store`; 404 when the host refuses or lacks the method, 502 or 503 when it did not answer; how the phone keeps both: The copies of images and visuals, below) and `GET /chat/file?t=<token>` (a file the chat cites; see Files in the
  chat), and `GET /chat/app?bot=&page=&dark=` (a page of a bot's app, or with `part=` one part of its data; [bot-apps.md](bot-apps.md#how-it-works)).
- **The copies of images and visuals** (`web/media-sw.js`, IndexedDB `agent-board-media`; the browser's HTTP cache gets nothing):
  - The engine marks what may be kept with `X-Copy`, a hash of what it is (for a visual the same in both themes and under any
    nonce), and answers 304 without the bytes to `If-None-Match` with it. A visual with an image its host did not answer for, and the
    "can't show this image here yet" page, carry none. The service worker keeps only a 200 with that header.
  - The page puts the message in the address (`&item=`, which the engine ignores): the copy goes by chat, file and message, and a
    request without one (a draft's thumbnail) is never kept. The worker answers from the copy, else fetches and keeps on the way. A
    request with `X-Check` asks it to compare the copy with the computer's; a new one gets `&v=<tag>` in its address.
  - A visual's copy has the engine's headers, so its own policy; the worker only changes the theme its first tag names. A frame without
    an origin never asks the service worker, so where there is one the frame allows an origin (`allow-same-origin`) and the policy's
    `sandbox allow-scripts` takes it away. The worker gives that frame nothing without that policy: an error or a login page
    comes under a `sandbox` that runs no script.
- **Mentions** (`engine/Sources/EngineKit/ChatMentions.swift`; the PWA's `mention*` functions in `lib.js`):
  - `chat.mentions {key}` → `{agents: [{ref, name, agent, place, machine, at}], bots: [{id, name, purpose, avatar}],
    chats}`. The agents are the engine's own board snapshot: every machine it reads (OrcaLink or the CLI), each
    session with an Orca session id and a title, newest first, at most 300, the chat itself left out. They are the
    same `worktree.ps` rows `orca worktree ps` and the owner's `orca-msg ls` read, already in memory, so they cost no
    call. The bots are the chat's host's `bots.list` (unpaused ones) with `bots.roster {withoutChats: true}`'s
    `specialty` as their purpose, read when the list opens (at most every 30 s), only where the host
    advertises `bots.mobile.v1`; their picture is the board's. `chats` says the host advertises
    `bots.chat-mentions.v1`, which reads a bot-chat token.
  - `chat.mentionPeers {key}` → `{bots: [{id, name, purpose, avatar, machine, address}]}`: the bots of the other machines
    the chat's host can ask, asked beside `chat.mentions` so the list never waits on them. The engine reads each machine
    over its own OrcaLink (a paired client reads every computer itself; Orca doesn't pass one's list on), all at once,
    with 3 s to answer. `pairedServerAsks.servers` says who is paired with whom: a machine whose key's fingerprint is a
    `serverKey` in the chat's host's list is a server of that host (`address` is `bot:<id>@<environment id>`); one whose
    own list has the host's key with `supported: true` is paired to it (`bot:<id>@client:<installation id>`, from
    `status.get`'s `hostDescriptor`). A server wins when both hold. A machine the engine has no OrcaLink with, or an Orca
    without the method, adds none. `machine` is the board's name for it; for the engine's own machine, the name the
    chat's host has for it, else what it calls itself.
  - `chat.mentionChats {key, botId}` → `{chats: [{id, title, home, at}]}`: `bots.chats {botId, callerSessionId}`,
    without the closed ones and the asking chat, the Home Chat first.
  - `chat.mentionFiles {key, query}` → `{paths}`: `files.searchPaths {worktree, query, limit: 16}` in the chat's
    workspace (folders end in `/`); a host without it (`method_not_found`) gives none.
  - The phone sends what each pick stands for (`expandMentions`): nothing is resolved on the engine. Orca's host reads
    the bot tokens and adds the bot's context for the agent; the agent token is plain text.
- **Other agents' messages:** Orca sends them as `role: user` messages; the host marks them with the message body's
  `from` (`kind: agent`, its `senders` with their saved name, agent kind and bot avatar, and `orchestration`: a
  `mail-notice` whose mails carry UTF-16 ranges of their subject, body and payload in the text, or a `task`) or
  `origin: automation-run` with `automationRun`. `ChatFrom` reads them (the mail's type from the header line above
  `Subject:`, the payload as a code block, Orca's own instructions to a bot left out; `senderIndex`, a mail's place in
  `senders`, where several share one address) and the item carries it as
  `from`; `agentMessage()` in `lib.js` draws the row from it. A host that doesn't send `from`, or mail whose ranges
  can't be read, still gets the row when the text starts with Orca's mail header (`──── From: … (address) (type)
  ────`, `Subject: …`, the body up to `[Reply: …]` or the rule): `parseMail()` reads it. Anything else stays your
  bubble.
- **Files in the chat** (`engine/Sources/EngineKit/ChatFiles.swift`, `mac/Sources/OrcaLink/FileLinks.swift`), the
  way Orca mobile opens a path a chat cites, over the same paired channel (never SSH, never the engine reading a disk):
  - The browser finds the paths in a message (`filePaths()` in `lib.js`, the same scan `markdown()` uses to draw them:
    inline code and plain text, not fenced blocks or URLs) once the message is whole, and sends them in one
    `chat.files {key, paths}` (at most 40, each once per chat).
  - The engine resolves each with `files.resolveTerminalPath {worktree, pathText, crossWorkspace: true,
    nativeChatContext: {tabId: structured-agent-session-<session>, sessionId}}`, Orca mobile's params for a chat. A
    workspace file comes back as `worktree-file` (read with `files.stat`/`files.readChunk`, in its own workspace); a
    file outside as `absolute-file` with a grant for this client (`files.statTerminalArtifact`,
    `files.readTerminalArtifactChunk`). Orca decides: it refuses `~/` on SSH and WSL workspaces, and an SSH
    workspace's files aren't read through `files.readChunk`, so those paths stay text. A host without the methods
    (`method_not_found`) keeps every path as text.
  - Each existing file gets an opaque token (16 random bytes) that maps on the engine to the card, its host, the chat
    and the resolution; it lasts 15 minutes past its last use. Answers are reused for a minute. The browser asks again
    for a token older than 10 minutes before opening it.
  - `GET /chat/file?t=<token>[&dl=1]` (same login and `Sec-Fetch-Site` checks as the other routes: only `same-origin`, so
    the phone starts every open from the board's own page, a PDF as a download, never in a new tab, which an installed
    app opens outside itself and the engine answers 403) streams the file
    from its host in 512 KiB reads, each read only once the previous part is written; `Range` (one range: `a-b`, `a-`,
    `-n`) answers 206 and 416, so a video seeks. A grant that lapsed (`terminal_file_grant_*`) is resolved again once.
  - What the response says: `Content-Type` from a fixed list by extension (images, video, audio, PDF; text and code
    as `text/plain; charset=utf-8`, HTML, XML and SVG source included), `X-Content-Type-Options: nosniff`,
    `Cache-Control: no-store`, and `Content-Security-Policy: sandbox; default-src 'none'` on everything but an inline
    PDF (the browser's viewer, which a sandbox blocks). Unknown types, `dl=1`, an SVG opened as a page, a text file
    whose first bytes hold a NUL, and files past the inline cap (text 2 MB, images 40 MB, PDF 100 MB; video and audio
    stream at any size) come as `Content-Disposition: attachment`. File contents and paths never reach the log.
  - The phone draws a known path as a link button (never an `href` to the path), keeps the answers in memory for the
    open chat only, and the service worker never keeps `/chat/file`.
  - `--demo`'s reply cites an invented image, a video, a PDF, a text file and a missing one (`ChatDemoFiles.swift`).
- **Untrusted text:** agent text goes through `markdown()` in `lib.js`, which escapes everything and writes only its
  own tags; links are http(s) or mailto. Its tests feed it `<script>`, `onerror=`, `javascript:` links and more, and
  check every tag and attribute in the output.
- **Logs** say when a chat opens or closes and a failed call's error code; never message text.
- **Background work** (`mac/Sources/OrcaLink/Subagents.swift`, `engine/Sources/EngineKit/Subagents.swift`,
  `backgroundWork()` and `backgroundSummary()` in `lib.js`): two sources, as Orca's own composer tray and its phone's worker strip read them.
  - The chat's workers: `orchestration.sessionWorkers {session}` on the chat's host (`ChatWorker`: title, agent,
    the Dispatch's state and the agent's activity, `host` local or remote, the worktree, the worker's chat session,
    start and end). The engine places each on the board: its chat's card by session id, else its workspace's newest
    chat by worktree id, which gives the machine and the card to open (only on a machine connected over OrcaLink).
    The host lists only the Dispatches it runs itself: the open ones it sent to a paired server come from the chat's
    Runs (the newest two), `orchestration.workerList {run, includeRemote}` (rows with a `server`) titled by
    `orchestration.taskList {run}`. No host call says which Runs a chat coordinates, so they are the Runs of the workers
    the chat's own `worker-start` steps in its stream printed (`ChatItem.workerStart`: the output's `dispatchId`, and
    its `runId` with `--json`, else the host's `orchestration.workerShow {dispatch}`, remembered per Dispatch), then
    those of the listed workers. When the stream's first page has no such step, up to three older history pages of 100
    are read once for the newest; a chat whose only starts are older than that lists none of its paired-server workers
    until it starts another. Such a worker has no worktree or chat in that answer, so the engine asks the board's other
    machines once (`orchestration.workerShow {dispatch}`; a machine that doesn't run it is asked again after a minute)
    and places it from that machine's answer; one whose Task lives on the paired server (no title on the chat's host)
    takes its chat's title. It reads them when the chat opens, with every new board (no faster loop of its own), when
    the stream's worker dock revision changes and when the stream brings a new `worker-start` step. A host without the
    method (`method_not_found`, `forbidden`) lists the child workspaces of the chat's workspace instead, on its newest
    chat, as the board's children summary does.
  - The chat's own background tasks: the stream's `backgroundTasks` roster (snapshot, reset and batch frames; absent
    keeps it, null clears it). Every one of its live `tasks` counts, whatever its kind (`agent`, `workflow`,
    `command`, `monitor`, `unknown`) or state; an older host's finished ones (`settledTasks`) don't, as in Orca mobile. A host
    that sends its child-work views (`children`) also derives `tasks` from them for every reader, so `tasks` alone
    holds all the live work; when the host says work runs that it doesn't list (`incomplete`) and lists none, one
    task of unknown kind stands for it. A task without a state is working (a monitor: monitoring), Orca's default.
  - Workflows and finished work, from a host with `agent-session.background-task-finished-runs.v1`: the engine declares it
    and `agent-session.background-task-child-views.v1` when it connects (`ClientCapabilities.chat`), and the roster then
    carries `children` (a view with a `workflow`: its phases' counts and agents; it stands for its task), `finishedRuns` and
    `lastSendAt`, the host's time of your latest message (what ended before it is `seen`). They change only the chat's
    stream: the board's rows come from other calls, and the Mac app, which has its own connection, declares neither.
    The host sends a phone's connection every failed agent and five others of each phase. `workflowRun()` in `lib.js` reads the
    counts against how the run stands.
  - The browser gets `chat.frame {key, tasks, finished}` and `{key, workers}` (each only when it changed; `finished` is
    left out when there is none) and `lib.js`
    counts, sorts and keeps the ended ones 30 minutes.
- `--demo`'s `@` list: the demo board's sessions, two bots (Researcher with three chats, Release Watcher) and a few
  invented paths. Its board has three more bots, in a group (`Demo.swift`): one with two chats that wait, one idle, one paused.
- `--demo` has one invented chat behind every card (`ChatDemo.swift`): steps (one failed, a compaction among them), a reply with code, a table and file paths, a
  worker's report and a script's status (other agents' mail), a permission, a question and a queued message (Send now steers it into the running turn, as Orca does); "Checkout redesign" also runs an in-session subagent, a shell command (`npm run dev`), a monitor and two workers (one on the build server, waiting), and one worker finished a few minutes ago. "Webhook retries" stopped at its session limit (Orca continues it at the reset;
  the switch turns that off and on), "Coupon codes" waits on a plan, after words between its steps and files a bot sent, "Search filters" is compacting its context, and
  "Price check for the promo" works with nothing to answer and two queued messages (Send all joins them to the running
  turn as one message), after a model switch made from the command line, while its provider retries a dropped
  connection and its plan shows a running step (and a step's output carries colour codes the chat leaves out).
  "Checkout copy, shorter variant" runs a workflow of three phases, one agent failed, after a subagent that finished; in "Promo banner", idle, a workflow
  and two subagents have finished, and a message sent there clears them as Orca's host does. Other writes are accepted and go nowhere.

### Usage of each account

`usage.accounts {refresh}` answers `{accounts: [{provider, account, windows, state, error, payPerUse, at, computers: [{host,
active}]}], missing: [{host, reason}]}` (engine `Accounts.swift`; the fields are `chat.usage`'s, `at` is when the reading was
taken). The engine asks every connected computer at once with Orca's `accounts.list`, which Orca allows paired devices and which
names no chat, so nothing is written, created or woken:

- `{refreshUsage: false}` when the sheet opens: the state Orca keeps for its own status bar; no request leaves the computer.
- `{refreshUsage: true, refreshProvider: "claude"}` on Refresh usage: the computer asks Anthropic for the usage of each of its
  Claude accounts (no tokens, no agent started) and answers within about 25 s; after 40 s the engine takes what the computer
  has. Refreshing every provider would start Codex's and Antigravity's programs, so it never does.

A reading belongs to the account it names (`usageMetadata.readingAccount`), never to the one selected now. Accounts are the
same when agent, e-mail and organization match (a host that doesn't say the organization matches by e-mail); one with no
e-mail stays its computer's own. The log has only counts and the time taken.

### Why the host ids can't be found

Checked against Orca's source (2026-12-14) and on a phone:

- Orca mobile takes the id as `host-<Date.now()>` when the phone first pairs with a computer and keeps it when it
  pairs again with the same computer key. Nothing in its UI, diagnostics report, logs or Android data shows it.
- The computer's `orca pair devices --json` lists each phone's `pairedAt` to the millisecond, but that is when the
  QR offer was created (the phone scans later), and a credential migration rewrites it. The first pairings are also
  older than Orca's logs. So the id can't be narrowed down to a range small enough to try.
- The desktop can't move a phone to a workspace: Orca mobile ignores the `activateWorktree` event that
  `worktree.activate` / `session.tabs.activate` send to clients.
- The only host-free links are a bot's (`orca://bot/<id>`), which the board uses.

### Access

- `tailscale serve` publishes the port on the tailnet over HTTPS and adds `Tailscale-User-Login` to each request.
  The engine answers 403 to every request (files and the WebSocket) whose login is not `AGENT_BOARD_OWNER`, and to
  a WebSocket whose `Origin` is not the board's own address (another page in the same browser).
- The engine listens on 127.0.0.1, so only `tailscale serve` and local programs reach it.
- The owner's login lives only in the service's config file, never in the repository.

### Setup on the computer

A Linux computer or a Mac, from a checkout of this repository. The first command builds the engine and installs it with the web
app and the service, for this user and with no sudo; run it again to update. The second turns the service on, once.

| | Linux | Mac |
|---|---|---|
| Install or update | `linux/install.sh` (with the Linux app) | `mac/install-server.sh` (needs Xcode; the [Mac app](../mac/README.md) is installed on its own) |
| Turn it on | `engine/phone-setup.sh` | `engine/phone-setup.sh` |

`engine/phone-setup.sh <port>` takes another port than 8445: pick one `tailscale serve status` does not list yet. It writes
`serve.env` (mode 0600):

```sh
AGENT_BOARD_OWNER=<your Tailscale login, from tailscale status --json>
AGENT_BOARD_PORT=8445
```

then starts the service and runs `tailscale serve --bg --https=8445 http://127.0.0.1:8445`. On Linux, `tailscale serve` without
sudo needs `tailscale set --operator=$USER` once. On a Mac the script finds Tailscale on the PATH or in
`/Applications/Tailscale.app`; `$TAILSCALE` names it anywhere else.

| What | Linux | Mac |
|---|---|---|
| The service | `~/.config/systemd/user/agent-board-serve.service`, wanted by `graphical-session.target` | the launchd agent `~/Library/LaunchAgents/dev.hfps.agent-board.serve.plist` |
| The config folder | `~/.config/agent-board/` | `~/Library/Application Support/agent-board/` |
| The engine and its start script | `~/.local/libexec/agent-board/` | `server/bin/` in the config folder |
| The web app, and the Android app it offers | `~/.local/share/agent-board/web`, `…/android` | `server/share/agent-board/web`, `…/android` in the config folder |
| The skill it keeps up to date at the bots that have it ([bot-apps.md](bot-apps.md#a-bot-of-another-computer)) | `~/.local/share/agent-board/skills` | `server/share/agent-board/skills` in the config folder |
| Bot pictures | `~/.cache/agent-board/avatars/` | `~/Library/Caches/agent-board/avatars/` |
| Its log | `~/.local/state/agent-board/serve.log`, and `journalctl --user -u agent-board-serve` | `~/Library/Logs/agent-board/serve.log`, and `start.log` for what failed before it |
| The settings it shares with the computer's app | `settings.json` in the config folder | the Mac app's preferences, `dev.hfps.agent-board` |
| The keys: Web Push (`vapid`) and the Firebase service account (`fcm`, from `agent-board-engine --fcm-account < key.json`) | the Secret Service, `dev.hfps.agent-board.push` | the login Keychain, `dev.hfps.agent-board.push` |

In the config folder on both:

| What | File |
|---|---|
| The service's config | `serve.env` |
| The tasks | `tasks/` |
| The copy of a task service's tasks | `task-service/` |
| The Inbox's rows (with their briefs), its plan and its settings (on or off, All branches, AI analysis, the models, today's counts) | `inbox/` |
| Phones' notification subscriptions | `push-subscriptions.json` |
| The Android app's phones (installation ID, public key, secret, prefs, open notifications' ids) | `android-devices.json` (0600) |

The AI keys come from the `skv` vault on both (groups `typesafe` and `anthropic`): the service starts through `agent-board-serve.sh`,
which runs the engine under `skv run`. macOS keeps a launchd agent out of external disks, so a Mac's `skv` must be on the internal one;
when `skv` does not run, the engine starts without AI and `start.log` says so. A [task service](tasks.md#from-a-task-service)'s address and token
come the same way, from the group `agent-board-tasks`.

```sh
# Linux
systemctl --user status agent-board-serve       # is it running
systemctl --user restart agent-board-serve      # after editing serve.env
# Mac
launchctl print gui/$(id -u)/dev.hfps.agent-board.serve
launchctl kickstart -k gui/$(id -u)/dev.hfps.agent-board.serve
# Both
tailscale serve status                          # the published ports
```

The service starts when you log in, and again when it dies. A Mac serves only while it is awake and you are logged in.

**Remove it**

- Linux: `engine/phone-setup.sh --off` takes the port off the tailnet and `systemctl --user disable --now agent-board-serve` stops the
  service.
- Mac: `mac/install-server.sh --remove` takes the port off the tailnet and removes the agent, the engine, the logs, the config folder and
  the notification keys. The Mac app, its settings and its pairings stay. When there are tasks or Inbox rows it stops and asks for
  `--keep-data` (the config folder and the keys stay) or `--delete-data`.

### One computer serves at a time

The computer that serves holds the Tasks list and the Inbox. Two computers serving would keep two lists, and nothing brings them
together. To move from one to the other:

1. On the old computer, stop the service and take its port off the tailnet: `engine/phone-setup.sh --off`, then
   `systemctl --user disable --now agent-board-serve` on Linux, or `launchctl bootout gui/$(id -u)/dev.hfps.agent-board.serve` on a Mac.
2. Copy `tasks/` and `inbox/` from its config folder to the new computer's. With a task service, save its address and a token there too.
3. On the new computer, install and turn it on as above. Its Orca must be paired with the same machines; the profiles are its own app's.
4. If you use the Android app, save the Firebase service account there too (`--fcm-account`).
5. On the phone, open the new address, install the app and turn notifications on again (the Android app: Settings › About ›
   **Change computer…**).
6. Remove the old install when the new one has what you need.

### Development

```sh
cd engine && swift build
AGENT_BOARD_OWNER=me@example.com .build/debug/agent-board-engine --serve 8445 --demo   # invented data, nothing real
node --test web/*.test.mjs                                                               # the PWA's pure parts
```

- `web/` needs no build: `index.html`, `app.js` (drawing, the connection, sheets and their grouped rows
  `row()`/`group()`, the `#chat=`, `#task=` and `#settings` routes), `settings.js` (the Settings list and screens),
  `chat.js` (the chat view), `inbox.js` (the Inbox tab, and the state pill and Go ahead the chat's AI card uses), `tasks.js` (the Tasks tab and a task's page; `lib.js` `tasksView` decides the list), `bots.js` (the Bots tab), `silence.js` (silencing the notifications), `viewer.js` (the chat's full-screen file viewer), `lib.js` (strings, Orca mobile's link, the sheet drag's decisions, the chat's Markdown
  and rows), `sheet.js` (`initSheetDrag(sheet, { backdrop, onDismiss })`, the drag
  to close, reusable for any bottom sheet), `saved.js` (the last board, the tasks and the recent chats in IndexedDB
  `agent-board`, and Clear saved data), `media-sw.js` (the copies of the chats' images and visuals), `toast.js` (the toast's swipe to dismiss), `glide.js` (a tap beside a list that still glides), `push.js` and `push-sw.js` (notifications), `shell.js` (the Android app's side), `update.js` (loading new screens), `share.js` (what other apps share into the Android app), `style.css`, `sw.js`
  (network first, the shell and the strings offline, also when `tailscale serve` answers 502), `manifest.webmanifest`, `icons/` (exported by
  `designer icons mac/resources/icon.designer.json`, with the app's icon), `phosphor.js` (generated by `linux/app/tools/gen-phosphor.py`) and `fonts` (a link to the Mac
  app's Inter).
- `tools/check-phone.mjs` drives the served PWA in touch-emulated Chromium (Playwright): no horizontal overflow in
  List, Projects and Runs at 360 and 390 px, light and dark, on the demo board and with worst-case rows added on top,
  the grouped sheets and Settings (no sideways scroll on the list and every screen, the group's colour differs from
  the body's, light and dark; the routes: a screen opens focused on its title, Back goes screen → list → board and
  the list keeps its scroll, a link to a screen, an unknown screen), the sheet drag (60% closes, 15% snaps back, a
  fast 15% flick closes), and the chat (no sideways scroll at 360 and 390 px, light and dark; Back closes a sheet,
  then the chat; other agents' messages are closed one-line rows that open and close on a tap, nothing under 12 px; the
  reply's cited files are links and the missing one text, the image opens full screen and zooms on a double tap, the
  text file in the text view, the video seeks, a long press and the viewer's ⋯ offer Download and Copy path (a chat's image: Download and Copy image do it, for the one on screen), Back
  closes a sheet over the viewer, then the viewer; `@` lists Agents, Bots and Files, a pick is a chip Backspace removes
  whole, a bot's chats one level down, Copy all and the draft keep the tokens, the sent message shows the chips), and
  what the phone keeps (its proxy can answer 502 as `tailscale
  serve` does with the engine stopped: the saved board shows with Updating… and then Offline, a chat opened before
  reads offline and Send says it needs a connection, Clear saved data empties both), its images and visuals (offline, checked without their bytes, swapped, tried again, gone with the chat), the floating tabs (gone reading down, back scrolling up, over no last row), the line of tabs and search (only the open
  tab's name, the pill staying put, the search of each tab: its field over the keyboard, its words kept on the button), the board's filter pills and the
  Inbox (no sideways scroll on the list and in the chat with its card, the chips with rows, the badge, no finished row
  under Waiting on you, the tab kept after a reload, no detail screen route, a row's tap opening the chat at the
  message and Back to the Inbox, a row with no chat opening in place, the plan's groups with No pending ask folded and
  opening, a row's brief, effort chip and reason, the AI card at the end of the chat with its whole brief, Go ahead
  answering the row and the card going, Archive and Unarchive, Settings › Inbox's AI switch and models, the whole Inbox and Tasks off and on with another open page following), the
  Tasks (the demo ledger by state and by project, a chip, the search; a state, a step, a merge, a new name and "not a task"
  showing on a second phone; Resume's draft with nothing sent; a chat opened at a message on an older page; the plan, start and stop of
  Old chats; worst-case, empty and offline lists), a chat's tasks (the pill beside the activity pill, its sheet, a task and Back,
  one finished on a second phone, Tasks off), the Tasks of a task service (an engine of its own with the invented one: the three views, a task, a comment, Resume,
  a change by an agent, the service away and refusing the token, Settings), a message saved for later (the pill, a reload, the swap, Undo, nothing sent), tasks on a message (Resume, the chat's sheet, what a card sends, sent, Tasks off), all the saved messages sent as one, and Edit and
  resend (no pencil without the capability, a refusal in words, a rewind that a second phone and a reload show too).
  Run it against `--demo` engines started with
  `LANG=en_US.UTF-8` and `LANG=pt_BR.UTF-8`; its header comment has the command. With a folder as its second
  argument it also writes the screenshots in `docs/screenshots`.
- The tabs follow the hfps kit's "Main navigation": `app.js` `placeTabs` picks the pill or the rail (`html.rail`: 600px wide
  or more, or 500px tall or less with no field in use, as the keyboard also makes a phone's window short), gives the
  pill one width for every tab (room for its longest name, smaller on a narrow phone, never under 12px) and measures `--tabs-cover`, which each list adds to its end; `lib.js` `navHiding` decides when the pill leaves.
  Something new at the bottom of a tab sits above `--tabs-cover` and follows `html.nav-hidden`.
- `tools/check-contrast.mjs` prints the WCAG contrast of the grouped surfaces' colours (`--group-back`, the
  sheet's body and Settings' page; `--group`; `--hairline`) and of the text on them, light and dark, from `style.css`;
  it fails when text is under AA.
- `agentboard-link chat <host> create|send|cancel|approve|answer|option|upload|capture …` (`mac/`) drives one structured
  chat from a terminal the way the phone does, and `capture` prints its stream's frames whole: for a throwaway chat
  only, as it prints chat text.
- **An install to try on a Mac**, apart from the real one: with `AGENT_BOARD_NAME=agent-board-try AGENT_BOARD_DEMO=1` in the environment,
  `mac/install-server.sh`, `engine/phone-setup.sh <port>` and `--remove` use folders, an agent and Keychain items of that name, with
  invented data.
- **CI** (`.github/workflows/ci.yml`, every pull request and push to `main`): `swift build` and `swift test` in
  `mac/` and `engine/` on macOS, and the engine's release build that a Mac installs; on Linux (the `swift:6.4.3-noble` image) the strings check, `node --test web/*.test.mjs`,
  `check-contrast.mjs`, the shared package's and the engine's tests, and `check-phone.mjs` in headless Chromium
  against two `--demo` engines, English and Portuguese at the same time; and the Android app's unit tests, lint and debug build. The Keychain and Secret Service tests are skipped there
  (`ORCALINK_SKIP_KEYCHAIN_TESTS=1`); they run on the developers' machines.
- The PWA's own words go through `t("…")` and are checked by `mac/scripts/gen-strings.py` like the apps' strings.
- `tailscale serve` must sit in front for any request to pass: without `Tailscale-User-Login`, even a local `curl`
  gets 403. To try it locally, add the header: `curl -H 'Tailscale-User-Login: me@example.com' http://127.0.0.1:8445/`.
