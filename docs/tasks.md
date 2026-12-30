# Tasks

What the person asked their agents to do, across every chat they type in, and where each request stands. The board follows
conversations and the [Inbox](inbox.md) says what needs an answer; the ledger follows the work itself: a plan left half done,
something parked, a job handed to another chat that never came back. An agent's own list can't do that: it sees one chat and
forgets what was put aside, so the engine keeps the ledger from outside.

The tasks have one of two sources. A computer with a [task service](#from-a-task-service) shows the tasks the agents keep there
themselves. Every other one has the ledger, which the rest of this page describes.

The ledger is kept by the engine that serves the phone (`agent-board-engine --serve`), one per computer that serves, and is **off by
default** (Settings › Tasks). The phone app shows and corrects it: one list with the last change first, the same tasks by state
or by project, filters, and a page per task ([phone.md](phone.md#tasks)).

| Recent | By state | By project | A task |
|---|---|---|---|
| ![](screenshots/phone-tasks-light.png) | ![](screenshots/phone-tasks-state-light.png) | ![](screenshots/phone-tasks-project-light.png) | ![](screenshots/phone-task-light.png) |

Code, in `engine/Sources/EngineKit/`: `Tasks.swift` (the ledger and everything that changes it), `TasksAI.swift` (what is
read and the model's call), `TasksSteps.swift` (what the engine reads in the words itself: sequences, what a release covers, what
waits on the person), `TasksPrompt.swift` (which task a prompt is about), `TasksComment.swift` (the person's comments), `TasksShown.swift` (who has the ball, when the person
last acted, the answers for old tasks),
`TasksServe.swift` (the apps' lines and intents, the dry run), `TasksImport.swift` (a list from a
file), `TasksDemo.swift` (invented data). The task service's: `TaskService.swift`, and `TaskServiceDemo.swift` (an invented one).

## From a task service

A task service is a small HTTP service where the agents keep the tasks: the one that takes a piece of work creates the task, notes what
it did and closes it. With one configured, the engine keeps a copy of its tasks and the phone's Tasks tab shows them ([phone.md](phone.md#tasks-from-a-task-service)).

- **To turn it on**, the engine needs both in its environment, and nothing in Settings:

  | | |
  |---|---|
  | `AGENT_BOARD_TASKS_URL` | the service's address, `https://tasks.example.com` |
  | `AGENT_BOARD_TASKS_TOKEN` | a token it accepts |

  They come as the AI keys do ([phone.md](phone.md#setup-on-the-computer)): the service's start script runs the engine under `skv run`
  with the group `agent-board-tasks`, when the vault has it.

  ```sh
  skv set agent-board-tasks AGENT_BOARD_TASKS_URL      # asks for the value
  skv set agent-board-tasks AGENT_BOARD_TASKS_TOKEN
  systemctl --user restart agent-board-serve           # Linux; on a Mac, the launchctl line in phone.md
  ```

  `serve.log` then says `tasks: from a task service`. With one of the two missing it says so and the ledger is used.
- **The ledger rests.** No chat is read for tasks, neither Anthropic nor TypeSafe is called for them, and nothing in `tasks/` is read or
  written. Without the two variables it goes on from where it stopped.
- **The copy** is `task-service/copy.json` in the config folder (0700, the file 0600), with the address it came from: another address
  starts a new one. The engine asks what changed every 30 seconds, and right after a comment.
- **When the service does not answer** the last copy stays, with when it was read and which it is: `refused` (401 or 403) or `unreachable`
  (no answer, any other status, or one it can't read). When it says its data went back in time, all of it is read again, and the
  old copy shows until the new one is whole.
- **What it sends there** is the person's comments, and nothing else. The token goes to that address alone: a redirect is not followed.
- **The log** has counts and statuses, never the token, a title or a text.

### What the service must answer

JSON over HTTP, with `Authorization: Bearer <token>` in every call; times are ISO 8601 in UTC. The engine makes two calls:

**`GET /changes?since=<cursor>`**: every task touched after that point, whole, as it is now, with only the history entries after that
point. Without `since`, everything.

```json
{ "cursor": 1047, "more": false, "stalled_after_days": 3,
  "tasks": [ { "number": 412, "project": "web-shop", "title": "Add a dark theme", "state": "doing", "status": "Colours done; the settings screen is next",
    "created_at": "2026-12-28T09:00:00.000Z", "touched_at": "2026-12-29T14:30:00.000Z", "links": ["https://github.com/acme/web-shop/pull/71"],
    "history": [ { "at": "2026-12-29T14:30:00.000Z", "what": "noted", "text": "Colours done; the settings screen is next", "state": "doing",
      "agent": "claude", "computer": "studio", "session": "orca_session_id:3f2a9c10", "folder": "/home/me/web-shop" } ] } ] }
```

| Field | |
|---|---|
| `cursor`, `more` | what to send as `since` next time; `more`: ask again now |
| `stalled_after_days` | a task in `doing` untouched for this many days is stopped. The engine works it out, since it is not a change |
| `number` | its name, for agents and people |
| `state` | `todo`, `doing`, `you` (waits on the person), `parked`, `done`, `dropped` |
| `status` | one line on where it stands; in `you`, what is expected of the person |
| `links` | addresses, of pull requests, releases or anything else |
| `history[].what` | `created`, `took`, `noted`, `waits`, `finished`, `parked`, `dropped`, `reopened`, `renamed`, `linked` |
| `history[].text` | the note, or `""` |
| `history[].state` | the task's, after the entry |
| `history[].agent`, `computer` | who and where; `computer` may be `null` |
| `history[].session`, `folder` | the Orca session id of the chat and its working directory; both may be `null` |

A cursor ahead of the service's own, after its data was restored to an earlier point: `409` with `{"code": "cursor_ahead"}`.

**`POST /tasks/<number>/note`** with `{"text": "…", "by": {"agent": "owner"}}`: the person's comment, up to 1,000 characters, kept in
the task's history. The answer is `{"task": {…}}`, where `touched_at` is the new entry's `at`; `404` when no task has this number.

### A comment on a service's task

1. It is kept at the service first, as a note by `owner`. When the service does not take it, nothing else happens and the words stay in the field.
2. It goes, word for word and read by no model, to the chat that last touched the task and is on the board (from the history's `session`), with the
   task's number and the request to act on it and update the task there. A busy chat queues it.
3. The phone shows under it what became of it: `sending`, `asked` (a chat got it), `closed` (none of the task's chats is on the board) or `unsent` (the chat did not take it; `tasks.retryComment` sends it again). The engine keeps this in the copy's file.

### What the apps get of it

The same `tasks` line ([below](#what-the-apps-get)) with **`source`**: `{host, updatedAt, trouble, commentMax}`. `updatedAt` is when the service last
answered, to the minute (null: never yet); `trouble` is `unreachable`, `refused` or null. The switch, model and cost fields are there and mean nothing.
In a task:

- **`number`** is there (and `id` is the same number), which is how the phone knows a service's task;
- a stopped one is `state` `you` with `stopped` and `quiet`; `expects` is the status of one that waits on the person;
- `status` is the service's, but after a comment of the person's on an open task it is what the agents said last;
- `newChat` is there whenever none of its chats is on the board and its project is;
- `steps` is empty; `chats` has only those on the board, the one that last touched it first, with the role `worked`;
- `history` lines have the service's `what`, with `agent` and `computer`; the person's have `by` `app` and, sent from this computer, `comment`;
- `links` may have the kind `link`; a pull request's `state` is what the board already knows, else `""`: GitHub is not asked;
- `outside`: the board has its project (by name, whatever the case) or one of its chats, and none is in the browser's profile. A task of a
  project the board does not have is in every profile.

`tasks.comment` and `tasks.retryComment` work; every other intent is refused (`unavailable`), since the agents keep these tasks.

`--demo --demo-task-service` serves an invented one in memory, with every state, and calls nothing.

## A task

- **State:** `todo` (asked, not started), `doing` (an agent owes work on it, or another chat its answer), `you` (it waits on the
  person; `expects` says for what), `parked` (the person put it off, or left it unfinished for another request), `done`, `dropped`
  (asked for, not finished, and it will not be: [below](#dropped)). Later proof finishes a task in any other state, parked too: a
  merge, a release that carries it, the other chat's result, the person's word.
- **Status:** one line on where it stands.
- **Steps**, only for work given as a sequence: each done or not, with its proof (a quote, `PR #20`, `v1.2.0`). A plan the person
  asked for is one task named for the work, with its phases as steps; "start with phase 1" starts it, and parking it keeps them.
  How an agent goes about one request is not steps ([below](#steps)).
- **Chats** it lives in, each with its part: `asked` (the request was typed there), `works` (a worker or a handoff), `consulted`
  (asked something), and since when its answer is awaited (`waiting`).
- **History:** every change with who or what caused it (`person`, `agent`, `mail` from another agent, `fact`, `app` for a
  correction or a [comment](#comments)), the short quote or the fact, when, and the chat and item, so the app opens the chat there.
- **Links:** the pull requests and releases that deliver it or one of its steps, with their state.
- When it was asked and last touched, and **quiet**: open and not mentioned for 5 days.

### Dropped

The person gave the work up for good. It is an end, like `done`: out of every count of open work, never quiet or old, not asked
about to Jev or GitHub, and deleted on the same clock. A new request like one of its steps is a task of its own.

- **Only the person drops a task:** by hand (the state, or an answer for an old task), in a comment, or in a chat, by a line of
  theirs that gives up a listed task. An agent that could not do it drops nothing, nor does the line that asked for it, and
  something given up that was never on the list opens no task. Putting it off is `parked`: "forget that for now" parks, "I won't do
  this any more" drops.
- **It keeps why:** the reason is its status (their own words when the model gives none; dropped by hand, the status stays as it was),
  and the history has the line or the comment. Its steps stay as they were.
- **Only the person takes it back:** by hand, in a comment, or by asking for the work again in the chat, which moves it as it would a
  parked one. What an agent says changes nothing of it, and a merge or a release seen in its chat is only recorded, also one from the turn
  that gave it up.

## Who has the ball

An agent works only when somebody writes to it, so a task its messages leave `doing` may be standing still. The test for
showing it in progress is whether it would move without the person. `Tasks.shown` answers it each time a task is sent; the
ledger keeps the state the messages gave.

A task shows **In progress**, whatever its ledger state but `done` or `dropped`, while a chat works on a turn whose prompt is about it
([below](#when-a-prompt-is-sent)), or while a chat owes the answer to a [comment](#comments) asked for in the last 24 hours,
unless the person set its state since. What it expected of them is not sent meanwhile.
Otherwise a task that is `doing` in the ledger shows, by the first of these that holds:

1. **In progress** when the person set that by hand (not by a comment, which says what is left, not that somebody is on it) and the engine applied no change to it since. A turn of its chat that
   changes nothing of the task leaves it so.
2. **In progress** while another chat or a worker owes it an answer asked for in the last 24 hours. After that it is not
   coming by itself.
3. **In progress** while an open pull request of it runs its checks.
4. Else **Waiting on you, stopped, your move**.

Every other state shows as the ledger has it; a ledger `you` asks something. When a chat stops on a question, the reading of
the turn sets `you` on the task the question is about. GitHub does not say whose job a merge is, so an open pull request whose
checks ended counts as the person's move, unless a chat still owes something.

That a chat works, stopped, waits on a question or has a turn not read yet says nothing by itself about any one of its tasks: it
changes neither what a task shows nor where it is in any order. A task changes only with:

- a prompt about it;
- a change the engine applied to it from a turn it read (the model's change tied to a line, a step ticked);
- a fact about it: its pull request merged, released, its checks started or ended;
- an answer another chat or worker owes it: asked, received, the worker gone without one, or the 24 hours ran out;
- the person's correction or comment in the app.

### When a prompt is sent

When a turn starts in a chat with open tasks (not done, dropped or discarded), the engine asks a decision model, TypeSafe's Jev
(`jev-1.16.0`, pinned), in one request, whether the prompt is about each of them: one, several or none.

- **Tied** (a probability of 0.7 or more, `Tasks.promptFrom`): the task shows In progress while the chat works on that turn and
  moves up at the prompt's time. When the person wrote the prompt, or answered a question's card, they acted on it (`actedAt`); in a
  turn that another agent's mail opened, they did not. The ledger's state does not change: the turn's reading decides it at the end.
- **Under the line, a failed call, no key, over the monthly limit or Tasks off:** nothing changes for any task. A prompt is asked
  about once, also when the call fails.
- **The turn ends, the mark ends**, also when a background command goes on ([below](#how-a-turn-updates-the-ledger)): the task
  shows what the reading and the rules above give. An approval pauses the turn, and the mark comes back with it. A message sent
  into a running turn is asked about too, and adds its tasks to that turn's.
- A message that carries a [comment](#comments) or [tasks' records](#resuming-a-task) is not asked about: its tasks are known. Sent together with other words, only
  those are.
- An engine that starts during a turn asks again. A chat whose last turn is still being read is asked right after that.
- A chat of a worker counts as any other when a task has it: its coordinator's mail is its prompt.

**Compared with the readings.** Each answer is one line of `prompts.jsonl` ([the store](#the-store)): time, chat, prompt item, task
ids, probabilities, model, version of the questions and tokens, with no text. Once the turn is read, another line says which tasks
the reading changed from that prompt to the next. This prints how often the two agree at a line, and calls nobody:

```sh
agent-board-engine --tasks-prompts      # [--line 0.7]
```

A prompt can be about a task the reading then leaves as it was, so the two never agree on all.

## The order

The task changed last (`changedAt`, by the list above) comes first, everywhere. By project, the first project is the one the person last acted in
(`actedAt`): their message moved or mentioned a task, or they corrected it in the app. A message counts from when it was written,
also when the agent's answer is what moved the task; a turn that another agent's mail opened does not count.

A task nobody works on and nothing changed for 3 days is **old**. By state folds those under a line per section, and the phone
goes through them one at a time with five answers (`tasks.sort`): still matters, parked, done, dropped, not a task. An answer is a
correction like any other, and the last one of each task can be taken back (`tasks.unsort`) until something else happens to it
or the engine restarts.

## Which chats

Those the person types in: a chat with at least one message of theirs (not another agent's mail, a Dispatch's task or an
automation's run). The first time a chat ends a turn its older messages are looked at for one, up to 1,000 items, without a
model. A chat they never typed in is not read for tasks; it appears on its coordinator's task. Only structured chats on a
machine connected over OrcaLink can be read.

**Only the person's own words create a task.** Another agent's mail, a Dispatch's task and an automation's run never do, in
any chat: what agents ask of each other is part of the person's task, not one of its own. Mail still moves a listed task it is
about (an answer that arrives, a worker's `worker_done`, progress, a question that leaves it waiting on them), adds the sending
or receiving chat to the coordinator's task with its part, and is in the history. When the person then types about what a mail
asked, their line can open a task.

## How a turn updates the ledger

A turn has ended when the main agent stopped, also while a background command or subagent it started still runs. Orca then keeps
the chat's `state` at `working`, but its `mainAgent.state` is `done` since `mainAgent.stateStartedAt`; the board carries that time
as `turnEndedAt`. A chat whose own page still says `working` is left for later. When the background work ends, only what is new
since is read. For a floating workspace's chat Orca gives `state` alone (`agent show`), so its turns are read once that work ends.

When the board shows that a chat ended a turn (or waits on a question), the engine reads the chat back to where it last
stopped and turns what is new into numbered lines:

- `person`: what they typed, or the option they picked on a question or plan card;
- `agent`: its words, the turn's last message nearly whole and the commentary before it clipped;
- `mail`: another agent's message;
- `fact`: what a finished step proves: `gh pr create`, `gh pr merge`, `gh release create`, a worker started, mail sent.

Then:

1. **Ids and facts first**, with no model: who answered whom, what merged ([below](#facts)).
2. **One model call** with those lines, the agent's message just before them (what a "yes" answers), the chat's open tasks and
   last 8 finished ones, the titles the person discarded, and the agent's offers still unanswered. Never the chat's history.
   A turn with nothing of the person's, in a chat with no open task, makes no call, mail or not.
3. **The engine applies the answer.** The model only proposes changes, each naming the line that shows it. The engine drops a
   change without such a line, and:
   - a new task needs a line of the person's: one tied to a line of mail is refused, also mail that says they asked or
     approved it, and an agent's offer is not a task. When the model names only the agent's report of finished work, the
     person's request before it opens the task;
   - a listed task the person gives up for good is [dropped](#dropped), on their own line only;
   - what the person puts off without refusing it is a parked task: something only they can do ("I have to find the time"), or
     work the agent offered to start ("not now, after the holidays");
   - a new task that is an open step of a listed one changes that one;
   - an entry that only writes a plan down (`plan`) leaves every phase to do and waits on the person, and a task without steps
     takes the title that comes with them, unless the person renamed it;
   - evidence older than the state it would change, or than the person's correction, changes nothing;
   - an agent's word does not finish a task that has a step left or a pull request GitHub shows open, unless it reports a merge
     or a release that covers the steps;
   - work called done that still needs something only the person can do waits on them ([below](#what-waits-on-the-person));
   - a quote that is not in the line is replaced by the line's own start, and a link not written in the turn is dropped;
   - a title the person discarded, or one like it, is not opened again in that chat;
   - a request for something else is not a "not now": a change that parks a task on the same words that ask for another is
     dropped when another chat or an open pull request owes something on it, or when it was not being done;
   - a plan the chat was doing and did not mention, with steps left, is parked by the message that sent the agent to another
     task, with the same exceptions.
4. The place read is saved after each piece, so a restart, a failed call or the switch goes on from there. A failed call is
   tried once more after 30 s, then with the next turn; an answer that can't be read twice leaves that piece out.

### Steps

The model proposes them; the engine decides, so that the same messages give the same steps and ticks.

- **Which tasks have them.** New steps are kept when the person's own words put them in order ("first… then…", a numbered list,
  phases), or when they are in a message of the agent that does and the person asked for that plan or accepted it. Any others are
  left out, and the task has none. Of a numbered list they are its own items, all of them, also when the model gave fewer or none;
  an answer that picks some ("only 1 and 3") keeps the model's.
- **What a merge or a release covers.** A line of an agent, a mail or a step that says something is merged or out is read against
  the open plans: the steps it names, by their words or their numbers ("phases 1 to 3"), are done with it as proof, and all of
  them when it says so ("all the steps", "the new checkout, complete"). What the same line says is still to come stays open, a
  phase only listed is not done, and the message that writes a plan down does none of it.
- **The model's ticks.** One is refused while the step's pull request is open, when the line only says the step is still to come,
  or when it names other steps and not that one.
- **The whole task.** With its last step covered, a task is done, also when a later request had parked it. Called done by the model
  on a line that reports a release (or a merge that names most of what is left), or by the person, it is done and the steps left
  are ticked with that proof, unless the line leaves something for later or names one phase only. A release awaited for the whole
  task does the same when GitHub shows it.

The words it looks for are Portuguese and English. In another language, only a numbered list the person writes or accepts gives
steps, and the ticks are the model's.

### What waits on the person

Work that is merged and still needs the person (their test, their authorization, a release only they can make) stays one task
waiting on them, with what is expected, whatever they ask for next; their word, or the release, finishes it. So a task called done
that comes with something expected of the person waits on them, and so does one finished in a turn whose answer says in plain words
that only they can do what is left ("falta você testar", "needs your approval") and names that work. When one release carries
several finished tasks, only the last asked waits, with that release; the others are done. A new task that waits for what a listed
one already waits for is that one.

### Facts

- **Pull requests:** the open tasks' links join the board's own check through `gh` (once a minute). A merge marks the step it
  delivers and is its proof; with no step and no other link left, it finishes the task, dated by GitHub. A merge older than the task's state is
  only recorded: what was said after it counts more.
- **Releases:** a version a task waits for (`v1.2.0`) is looked for among its repository's releases every 5 minutes, also
  under a prefixed tag (`app-v1.2.0`), and lands the same way.

Without `gh` signed in, links stay `unknown` and only a step seen in the chat moves them.

### Other chats

Nothing is guessed: Orca's ids link them.

- `worker-start` prints a Dispatch id; the machine that runs it says which chat it is. The worker is `works`, awaited.
- Mail sent (`orchestration send`, `orca-msg send`) names the chat it goes to and prints a message id. A handoff is `works`,
  anything else `consulted`; it is awaited unless it is a reply, or a status the model does not name as handing work over. When only a bot or a Dispatch was named, the chat
  that receives that message id takes its place.
- Mail that arrives names its sender and Dispatch. From an awaited chat it closes the wait and says so in the history; a worker
  only by its `worker_done`, since its questions leave it working. An answer that never comes leaves `waiting` on that chat.
- A `worker_done` whose payload says `outcome: failed` closes the wait as **failed** in the history. That mail, as the
  evidence of a change, finishes nothing.
- A worker that is gone sends nothing, so Orca's state of its Dispatch is read: `failed` or `stopped` (abandoned too) with
  no report closes the wait at once, and the history says which. `completed` without a report and `unverifiable` close
  nothing. The chat that started it is asked (`orchestration.sessionWorkers`, else `worker-show` for a paired server's
  worker, from that computer's record) after each of its turns and, while a wait is under 24 hours old, at most once a
  minute. No open wait, no question.
- A failed or gone worker changes only the wait: the task's state is what the messages gave, and the person alone ends it
  by hand. What the coordinator's chat does next moves it as any turn does.

Which task a handoff belongs to is the model's choice; when it says nothing and the turn changed one task, or the chat has one
open, it is that one. What is sent after a mail that belongs to no task of the chat is that mail's business, and joins none
this way.

The same request typed in two chats makes two tasks. When their titles nearly match in one project, the newer one carries
`suggest` with the other's id; joining them is always the person's act.

## The person's corrections

They win. A state, step or title set by hand stays until evidence later than it, which the history shows next to the
correction. A discarded task leaves the apps and is kept on disk only so that it does not come back.

## Comments

The person writes on a task (`tasks.comment`, up to 2,000 characters, in any state) and the engine answers there. The comment is
kept in the history first; then one call of the Tasks model reads it with the task's title, state, steps, links and last 12
events, and says what it changes and whether the agent has to be asked. A task's comments are read one at a time, in order.

- **What it says counts as a correction**, dated when it was written: the state, what is expected of the person, the status, the
  steps. Evidence older than it changes nothing after, and it changes nothing that later evidence already did.
- **One that gives the task up** drops it, keeps the reason and asks nobody.
- **A chat is asked only when needed:** the comment asks what the ledger cannot answer, asks for news or for more work, or leaves
  the state open. The one other chat at work on the task is asked; else, or with several at work, the one it was asked in. The
  message goes as the phone's chat sends one, so a busy chat queues it.
- **The engine writes the message** from a fixed frame, in the computer's language: that it comes from the Tasks list on its
  owner's behalf, the task's title, the comment word for word, and the model's question, of which only one sentence ending in "?"
  and up to 200 characters is taken (else a fixed question). It asks for the state in words, and tells the agent not to start
  or resume work unless the comment asks for it. Its first and last lines carry the comment's id (`tc-` and 8 hex digits).
- **The answer belongs to that task.** The id in the message ties the turn it opens: the agent's last words enter the history, and
  the turn is read with that task alone, so it opens no task and moves no other (a pull request the turn merges still counts
  for the task it is linked to). A chat the person never typed in is read for that turn only. When the host joins the message to
  others, the turn is read as any other, and the answer still enters the history.
- **What became of it** is on the comment (`outcome`):

| `outcome` | |
|---|---|
| `reading`, `sending` | on its way; after a restart, `unread` or `unsent` |
| `read` | applied, nobody asked; `why` when nothing changed |
| `asked` | applied, and `chat` got `ask`; `waiting` since when, until its turn ends |
| `closed` | applied; somebody had to be asked and no chat of the task is on the board. The task carries `newChat`, a workspace of its project where the phone can start one |
| `unread` | the model did not read it: `why` is `key`, `limit` or `failed` |
| `unsent` | the chat did not take the message (its machine is off, it refused): nothing of the comment is applied |

  `tasks.retryComment` reads an `unread` one again, and sends an `unsent` one again as it was read, unless the chat already has it.
- A notification about a chat whose last message is a comment says only the chat's title, what happened and where.

## Resuming a task

Agents have no access to the list. What it knows of a task goes to one in the message with which the person resumes it: the
card of **Resume in the chat**, of a new chat of the project, or added from the chat's own tasks ([Tasks on a
message](phone.md#the-chat)). The phone builds it from the task it already has (`taskRecord`, `web/lib.js`), with no model, when the
person sends the message: their words first, then the record of each card.

- **What it says, in this order:** that it comes from the Tasks list, which is kept from outside and may be wrong or old, so the agent
  first tells whether it is right and what is really left, then goes on with this task only; the title and state; what the
  person asked (the line that created the task, and their last ones that changed it or commented on it, each with its time);
  the steps, with the proof of those done; the links with their state; where it stands and what is expected of the person; the last events.
  In a new chat, also the task's chats, by title and machine, which may be closed. The words are those the history has: a quote, not the whole message.
- **At most 3,000 characters** (`RECORD_MAX`, under 1,000 tokens), so a long task gives its first line, its last lines and events, the first steps
  left and the last links, and says how many steps, links and chats are not there. A quote has up to 300 characters and is cut between words.
- **Several in one message** share 9,000 characters (`TASKS_MESSAGE_MAX`, about 3,000 tokens), the person's words included: three whole
  records, and from there each gets shorter, what a short one leaves going to the others. A record is not worth sending under 1,000 characters
  (`RECORD_MIN`), so eight tasks fit with a few words; past that the phone refuses. The first record says for all of them that the list may be
  wrong and to go on only with those tasks. One alone goes with any number of words.
- **Its turn is that task's.** The first and last lines carry the task's id (`tr-<id>`), so with no model's guess each task whose record the
  message has shows In progress while the chat works, and the turn is read with those tasks alone, as [a comment's](#comments). The list
  reads each record as "Let's go back to the task", never its old quotes. Words written around the records are read as any
  message, for every task of the chat; words changed between a record's two lines reach only the agent. Without the first line, it is a message as any other.
- **On the board** Orca has the start of the message, 200 characters on one line. The engine shows the person's words and the titles of the
  tasks it can name there (`withoutTaskRecords`), in the chat's card, a notification and wherever a chat without a title goes by its
  message. A message cut there may have a record further on, so the chat is read to know, with no model.
- A chat that gets the record of a task it is not part of joins it as one that works on it.

### The record of a service's task

It has the number, title, state and project, where it stands or what is expected, up to 6 last history entries, up to 5 links, and asks the
agent to take the task by its number at the service and keep it updated there. The limits and the marks are the same.

## Importing a list

The expected way to start: one JSON file of tasks, written outside from the chats' transcripts, goes into the ledger as if the
engine had built it, with an `imported` line at the end of each history.

```sh
agent-board-engine --tasks-import list.json
```

The command checks the file and leaves it in `tasks/import/` in the [config folder](phone.md#setup-on-the-computer) for the running service, the ledger's only
writer, which takes it in at its next read of the board (also with Tasks off) and answers how many tasks were added, updated and
kept, and which chats of the file it did not find. A wrong value refuses the whole file and names the place
(`tasks[3].state: unknown value`).

- **Twice is once.** A task is its `key`. The same file again changes nothing. A newer version of the file updates only tasks
  nothing happened to since they were imported: those corrected, discarded, joined into another or moved on stay as they are.
- **Chats** are matched by the Orca session id when given, else by title, project folder and computer, when exactly one chat of
  the board fits. A chat that is not on the board keeps its title as plain text on its tasks, and is linked if it appears.
- **`readThrough`** says up to when a chat was read. Once Tasks is on, the turns after it are read (one catch-up, under the
  monthly limit) and nothing before it. A chat with no such moment starts from the moment Tasks is turned on.

```json
{
  "version": 1,
  "chats": [
    { "id": "c1", "computer": "Build server", "project": "web-shop", "title": "Checkout redesign",
      "transcript": "3f2a9c10-0000-4000-8000-000000000001", "session": null,
      "readThrough": "2026-12-20T18:03:00-03:00" },
    { "id": "c2", "computer": "Build server", "project": "web-shop-cart", "title": "Cart totals",
      "transcript": "3f2a9c10-0000-4000-8000-000000000002", "readThrough": "2026-12-20T17:40:00-03:00" }
  ],
  "tasks": [
    { "key": "web-shop/checkout-em-tres-passos",
      "title": "Refazer o checkout em três passos",
      "state": "you",
      "stateAt": "2026-12-20T18:02:00-03:00",
      "expects": "Revisar o PR #42 e dizer se pode fazer o merge.",
      "status": "O primeiro passo está no PR #42; os totais estão com outro chat.",
      "steps": [
        { "title": "Separar a página em três passos", "done": true, "proof": "PR #42", "at": "2026-12-20T17:00:00-03:00" },
        { "title": "Totais do carrinho", "done": false } ],
      "chats": [
        { "chat": "c1", "role": "asked" },
        { "chat": "c2", "role": "works", "waiting": "2026-12-20T16:30:00-03:00" } ],
      "history": [
        { "at": "2026-12-19T10:00:00-03:00", "by": "person", "text": "pode seguir com os três passos", "chat": "c1", "state": "doing" },
        { "at": "2026-12-20T17:00:00-03:00", "by": "fact", "text": "PR #42", "chat": "c1", "step": 1 },
        { "at": "2026-12-20T18:02:00-03:00", "by": "agent", "text": "Posso fazer o merge?", "chat": "c1", "state": "you" } ],
      "links": [ { "kind": "pr", "repo": "acme/web-shop", "ref": "#42", "state": "open", "step": 1 } ],
      "asked": "2026-12-19T10:00:00-03:00",
      "touched": "2026-12-20T18:02:00-03:00" }
  ]
}
```

| Field | |
|---|---|
| times | ISO 8601 with an offset or `Z` |
| `chats[]` | `id`: a name inside the file. `computer`: the machine's name on the board, or the host name or `local` for the one that serves; a name the board does not know narrows nothing. `project`: the folder's name. `title`: as Orca shows it. Optional: `session` (the Orca session id), `transcript` (tells apart two chats not found that share a title), `readThrough` |
| `tasks[]` | required: `key` (stable, never reused), `title`, `state`, `chats` (the one it was asked in first), `asked`, `touched`. Optional: `stateAt` (else the last history entry with a state, else `touched`), `expects` (for `you`), `status`, `steps`, `history`, `links` |
| `steps[]` | `title`, `done`, `proof`, `at` |
| `tasks[].chats[]` | `chat`, `role` (`asked`, `works`, `consulted`), `waiting` (since when its answer is awaited) |
| `history[]` | `at`, `by` (`person`, `agent`, `mail`, `fact`), `text`, `chat`, and `state` when it changed the state or `step` (from 1) when it finished one; with neither it is a `note` |
| `links[]` | `kind` (`pr`, `release`), `repo` (`owner/name`), `ref` (`#42`, a tag), `step`, `state` (left out: the engine asks GitHub while the task is open) |

## The history of a chat

Turning Tasks on does not read the past. Without an import, or for a chat it left out, the person asks for one chat's history, or that of the chats active in the last days (Settings › Tasks › Old chats on the phone):

1. `tasks.planHistory` reads the chats, without a model, and says how much there is (messages, pieces, about how much it costs).
2. `tasks.startHistory` reads each from its start, in pieces of whole turns up to 20,000 characters, through the same steps as
   a live turn, so each piece gets the list as the one before left it.

It can be stopped, stops at the monthly limit or after a failed call, and goes on from the last piece when started again. That
chat's new turns wait until it ends.

## The switch, the model and the costs

- **Off** (the default): no chat is read, no call is made and the apps get no task; the ledger stays on disk. It is
  independent of the Inbox. On again, each chat goes on from where it stopped.
- **Model:** `claude-haiku-5-5` (the default), `claude-sonnet-5-5` or `claude-sonnet-5-6` (at low effort; the ledger only), through the same key (`ANTHROPIC_API_KEY`) and call shape
  as the Inbox's briefs ([inbox.md](inbox.md#ai-analysis)).
- **Costs:** each call is recorded with the Inbox's ([Costs](inbox.md#costs)), marked `feature: "tasks"`; the AI costs page
  splits by feature. **The monthly limit covers both:** reached, both stop. Turned back on by hand, Tasks stays on until next
  month or a new limit.
- **Which task a prompt is about:** Jev, through the Inbox's key (`TYPESAFE_API_KEY`); without it only that part is off. Measured on
  seven invented prompts, twice each, on 2026-12-24, with two or three open tasks: 730 to 970 tokens, US$0.00003 to 0.00004 a
  prompt, in 0.20 to 0.39 s. A yes to a question, a "continua", a task named outright, two tasks in one message and something new
  were all placed right, every probability at 0.01 or less, or 0.98 or more (`TasksPromptLiveTests`, off unless `TASKS_LIVE=1`).
- **What it costs to read turns:** measured on five invented chats of 3 to 13 short turns on 2026-12-24, three times each, Haiku took about
  US$0.0006 a turn read live and US$0.002 for a chat from its history; Sonnet 5.6 US$0.012 and US$0.026, about 18 and 14 times
  as much. Both answer in 3 to 4 seconds.

- **What a comment costs:** Haiku took US$0.0002 to 0.0004 and 1 to 4 seconds each (1,600 tokens in, 70 to 430 out) on five invented
  ones on 2026-12-24 (`TasksCommentLiveTests`). A correction and "it is ready, I tested it" asked nobody; "where does it stand?",
  "I think something changed here" and a request for more work asked the chat. The task waits on the owner's review, and
  no question may speak to the agent as if it were the owner ("sua revisão"): the agent is "you", the owner is in the third person.

- **Giving up against putting off:** five phrases of each, in Portuguese and English, each as a message in the chat and as a comment, on
  2026-12-24 (`TasksDroppedLiveTests`): Haiku placed all 20 right, asked no chat, and took US$0.007 in all.
- **Mail beside a listed task:** eight mails asking for new work and two about the task, in Portuguese and English, twice
  each, on 2026-12-25 (`TasksMailLiveTests`): Haiku left the task as it was in all 16, moved it in all 4, proposed no task
  from mail, and took US$0.011 in all.

### Judged on

`TasksLiveTests` (off unless `TASKS_LIVE=1`) runs a real model over an invented chat in Portuguese: a question, an offer never
taken, a proposal and "sim", a three-step plan diverted after the first, two requests in one message, a "not now", a worker that
reports and a chat that never answers. Haiku and Sonnet both end with the right tasks and no invented one. Haiku left the
diverted plan in progress, so the engine parks it itself. Nine shorter chats cover what went wrong on real ones: work delivered or handed off before another request, a plan in phases
stopped after the first, one deliverable under two names, something the person postponed, one request with the agent's own list of
how to do it, a plan shipped in one release and told by mail, a merge only the person can release, two of them in one release, and
the last three kinds together in English.

Haiku, three runs of each chat turn by turn and three from history (2026-12-24): the states, which tasks have steps and which are
ticked were the same and right in 58 of 60. In the other two it left out one request altogether; those two chats, repeated eight
times each way, were right in all 32. It quotes less exactly than Sonnet, and reading a history it sometimes lists "publish the
new version" as a finished task of its own.

## What leaves the computer

- **To Anthropic**, when a turn ends: the lines above, the chat's title and project, and its tasks; when the person comments on a
  task: the comment, the project and that task with its links and last events.
- **To TypeSafe**, when a turn starts or a message goes into a running one, in a chat with open tasks: the prompt (another agent's
  mail too; the middle of a long one cut out), the last 1,500 characters of the agent's message before it, and each open task's title
  with what it expects or, without that, its status (300 characters).

The log gets counts, timings and errors only,
never a title, a quote or a message.

## The store

`tasks/` in the [config folder](phone.md#setup-on-the-computer) (0700, files 0600, written atomically): one file per task (`t<id>.json`), `chats.json` (how far
each chat was read, whether it is followed, its unanswered offers, the ids of the last 1,000 messages between chats, tasks joined into
others and imported chats not found yet), `prompts.jsonl` (Jev's answers and what the readings changed, 180 days, no text) and
`settings.json` (`on`, `since`, `model`, `limitOverride`). Finished tasks, done or dropped, untouched for 180 days are deleted.

## What the apps get

On the board's WebSocket, a **`tasks` line**: `{full, tasks, removed, on, offByLimit, limit, missing, model, usd, unknown, calls,
history}`. The first, and the first after each `client.hello`, has every task, those outside the browser's profile marked
`outside` (a task is in a profile when one of its chats is): the Tasks tab leaves them out, and a chat of another profile, which
a notification or a worker's row opens, still shows its own. Then only those that changed and the ids that left. `on` is false while the limit holds it off
(`offByLimit`). `missing`: the env keys it lacks. `usd`, `unknown` and `calls` are today's. `history`: `{running, chats, pieces,
done, ended}` or null; `ended` is `stopped`, `limit` or `failed` when it did not reach the end.

A task:

| Field | |
|---|---|
| `id`, `title`, `state`, `stateAt`, `project` | `state`: as it shows ([above](#who-has-the-ball)). `project`: that of the chat it was asked in |
| `stopped` | with `state` `you`: nobody works on it and nothing was asked |
| `dropped` | with `state` `done`: given up. A page that does not know it shows the task as Done, with the reason. A history line or a comment that dropped the task has the same pair |
| `expects`, `status` | "" when there is nothing to say |
| `steps` | `[{title, done, proof?, at?}]` |
| `chats` | `[{id, cardId, title, machine, project, role, waiting?, chat, mobile?, working, asking}]`, the one it was asked in first; `chat`: it opens with `chat.open {key: cardId}`; `asking`: it waits on the person (a question, an approval, a blocked turn) |
| `history` | newest first: `[{at, by, what, state?, step?, text, chat?, item?}]`; `chat` is a `chats[].id`, `item` the message to open it at. `what`: `state`, `step`, `handoff`, `answered`, `failed`, `stopped` (a worker), `merged`, `released`, `renamed`, `joined`, `imported`, `note`, `comment`, `reply` (the agent's answer to one). An imported line has no `item`. A `comment` has `comment: {ref, outcome, state?, expects, status, steps, ask, why, chat?, waiting?}` ([above](#comments)), with what it changed |
| `links` | `[{kind: "pr"|"release", ref, url, state, step?}]`; `state`: `unknown`, `open`, `draft`, `merged`, `closed`, `pending`, `published`; `step` counts from 1 |
| `askedAt`, `touchedAt`, `quiet` | |
| `changedAt` | when the task last changed ([above](#who-has-the-ball)); the apps order by it |
| `actedAt` | when the person last acted on it; absent when they never did |
| `suggest` | another task that may be the same one |
| `newChat` | the workspace for a new chat, when the last comment is `closed` |
| `outside` | none of its chats is in the browser's profile |

**Intents**, each answered with a `reply`:

| Intent | |
|---|---|
| `tasks.setOn {on}`, `tasks.setModel {model}` | |
| `tasks.setState {task, state, expects?}` | `state`: any of the six, `dropped` by its name |
| `tasks.rename {task, title}` | |
| `tasks.comment {task, text}` | answered once it is kept; its outcome comes with the task |
| `tasks.retryComment {task, comment}` | `comment`: its `ref`, `unread` or `unsent` |
| `tasks.setStep {task, step, done}` | `step` counts from 1 |
| `tasks.merge {task, other}` | `other` joins `task` and is gone |
| `tasks.keepApart {task}` | drops its `suggest` for good |
| `tasks.discard {task}` | "this is not a task" |
| `tasks.sort {task, answer}` | an old task's answer: `keep`, `park`, `done`, `drop` or `discard` |
| `tasks.unsort {task}` | takes the last `tasks.sort` back; refused (`conflict`) when the task changed since |
| `tasks.planHistory {chat}` or `{days}` | `{chats: [{chat, title, messages, pieces, usd}], messages, pieces, usd}`; 7 days by default |
| `tasks.startHistory {chats}` | the plan's `chat` ids |
| `tasks.stopHistory` | |

`--demo` serves an invented ledger on the demo board's chats, in memory, and calls no model (a prompt is always about the task its chat was asked last): several projects, every state, a plan with steps, a task
in three chats, one awaited, one whose chat stopped, a suggested merge, and old ones to go through. Corrections work; a history can be started and stopped, and
changes nothing. A comment with "?" asks the chat, "done" and "later" change the state, "fail" is not read, and anything else changes nothing;
"Holiday notice in the footer" (done) has its chat closed.

## The dry run

Reads one real chat's whole history as a first start would and prints its list as Markdown, with the cost. Nothing is saved.

```sh
skv run anthropic -- agent-board-engine --tasks-dry-run <chat> > list.md      # [--model claude-sonnet-5-5] [--wait 20]
```

`<chat>`: an Orca session id (with or without `orca_session_id:`) or a card id. The size and the estimate go to stderr before the
first call. The machine that runs the chat must be paired and connected; `--wait` is how long to wait for the connections (10 s).
It does not look at the switch or the monthly limit.
