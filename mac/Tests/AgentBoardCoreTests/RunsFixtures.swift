import Foundation
@testable import AgentBoardCore

// Orca 1.4.305 answers to `orca orchestration … --json --full`, recorded on a real Mac and its paired server, cut
// down to a few rows with the ids, paths and texts replaced. The shapes (field names, nulls, the string `result` and
// `payload`, the two time formats, the `server` rows, the `peer:` mirror) are as Orca printed them.

/// `run-list --environment local --limit 100 --full` (`result`).
let REC_LOCAL_RUNS = """
{"runs":[
 {"id":"run_aaaa00000001","objective":"Board 0.7: Runs view","coordinator_handle":null,"consumer_generation":1,"legacy":0,
  "created_at":"2026-12-10T13:15:12Z","updated_at":"2026-12-10T13:15:12Z"},
 {"id":"run_unbound","objective":"Mail from terminals in no Run","coordinator_handle":null,"consumer_generation":0,"legacy":0,
  "created_at":"2026-12-09T02:08:22Z","updated_at":"2026-12-09T02:08:22Z"},
 {"id":"run_aaaa00000002","objective":"Old terminal-coordinated Run","coordinator_handle":"term_0000aaaa-0000-0000-0000-000000000001",
  "consumer_generation":1,"legacy":0,"created_at":"2026-09-03T12:18:53Z","updated_at":"2026-09-03T12:18:53Z"}]}
"""

/// `worker-list --environment local --limit 100 --full` (`result`): two local workers with projections, one row
/// observed on the paired server (states only), one abandoned worker of an older Run.
let REC_LOCAL_WORKERS = """
{"workers":[
 {"dispatchId":"ctx_local_live","taskId":"task_live","runId":"run_aaaa00000001","workerState":"ready","dispatchStatus":"dispatched",
  "agentTerminalHandle":"structworker_live","terminalState":"retained","coordinatedFrom":null,
  "resource":{"id":"wtr_1","ownershipState":"owned","releaseState":"retained","terminalHandle":"structworker_live",
   "worktreeId":"repo-1::/Users/dev/wt/runs-view","endpointIncarnation":"structured:sess-live","originDispatchId":"ctx_local_live"},
  "projection":{"id":"ctx_local_live","dispatchId":"ctx_local_live","taskId":"task_live","runId":"run_aaaa00000001","role":"worker",
   "parent":null,"provider":{"id":"claude","model":"claude-opus-5-5"},"host":{"kind":"local","id":"local"},
   "workspace":{"id":"repo-1::/Users/dev/wt/runs-view","kind":"folder_or_worktree"},
   "stage":{"worker":"ready","dispatch":"dispatched","detail":"input_accepted","activity":"working"},"outcome":"in_progress",
   "liveness":{"verdict":"live","observedAt":1797001414390,"source":"execution_host"},
   "attention":{"categories":[],"requiresAction":false}}},
 {"dispatchId":"ctx_remote","taskId":"task_remote","runId":"run_aaaa00000001","workerState":"succeeded","dispatchStatus":"completed",
  "agentTerminalHandle":null,"terminalState":null,"resource":null,
  "server":{"environmentId":"00000000-0000-0000-0000-00000000c0de","name":"CachyOS","asOf":"2026-12-11T15:01:56Z"}},
 {"dispatchId":"ctx_local_done","taskId":"task_done","runId":"run_aaaa00000001","workerState":"succeeded","dispatchStatus":"completed",
  "agentTerminalHandle":"structworker_done","terminalState":"released","coordinatedFrom":null,"resource":null,
  "projection":{"id":"ctx_local_done","dispatchId":"ctx_local_done","taskId":"task_done","runId":"run_aaaa00000001","role":"worker",
   "parent":null,"provider":null,"host":{"kind":"local","id":"local"},
   "workspace":{"id":"repo-1::/Users/dev/wt/reply","kind":"folder_or_worktree"},
   "stage":{"worker":"succeeded","dispatch":"completed","detail":"settled","activity":"unknown"},"outcome":"succeeded",
   "liveness":{"verdict":"exited","source":"execution_host"},"attention":{"categories":["root_completion"],"requiresAction":false}}},
 {"dispatchId":"ctx_old","taskId":"task_old","runId":"run_aaaa00000002","workerState":"abandoned","dispatchStatus":"failed",
  "agentTerminalHandle":"term_0000bbbb-0000","terminalState":"retained","coordinatedFrom":null,"resource":null,
  "projection":{"id":"ctx_old","dispatchId":"ctx_old","taskId":"task_old","runId":"run_aaaa00000002","role":"worker","parent":null,
   "provider":null,"host":{"kind":"local","id":"local"},"workspace":{"id":"repo-2::/Users/dev/wt/handoff","kind":"folder_or_worktree"},
   "stage":{"worker":"abandoned","dispatch":"failed","detail":"abandoned","activity":"unknown"},"outcome":"failed",
   "liveness":{"verdict":"unverifiable","reason":"missing_status"},
   "attention":{"categories":["failure","interruption","unverifiable"],"requiresAction":true}}}],
 "counts":{"retained":247,"released":86},"page":{"limit":100,"total":413,"hasMore":true,"nextCursor":"eyJ2"},
 "warnings":["Showing 100 of 413 Dispatches, newest first; more are on later pages."],"scope":{"source":"all"}}
"""

/// `run-list --environment CachyOS --limit 100 --full`: the mirror of the local Run, and a Run of its own.
let REC_REMOTE_RUNS = """
{"runs":[
 {"id":"run_bbbb00000001","objective":"Coordinated from Studio Mac","coordinator_handle":"peer:peerconv_0a0b0c0d0e0f",
  "consumer_generation":1,"legacy":0,"created_at":"2026-12-10T13:15:13Z","updated_at":"2026-12-10T13:15:13Z"},
 {"id":"run_bbbb00000002","objective":"Cost review of the build farm","coordinator_handle":null,"consumer_generation":1,"legacy":0,
  "created_at":"2026-12-03T19:58:52Z","updated_at":"2026-12-03T19:58:52Z"}]}
"""

/// `worker-list --environment CachyOS --limit 100 --full`: the mirrored worker, with its workspace there.
let REC_REMOTE_WORKERS = """
{"workers":[
 {"dispatchId":"ctx_remote","taskId":"task_remote","runId":"run_bbbb00000001","workerState":"succeeded","dispatchStatus":"completed",
  "agentTerminalHandle":"structworker_r1","terminalState":"retained","coordinatedFrom":"Studio Mac",
  "resource":{"id":"wtr_b1","worktreeId":"repo-9::/home/dev/orca/workspaces/app/cr01","endpointIncarnation":"structured:sess-remote"},
  "projection":{"id":"ctx_remote","dispatchId":"ctx_remote","taskId":"task_remote","runId":"run_bbbb00000001","role":"worker",
   "parent":null,"provider":{"id":"claude","model":"claude-sonnet-5-5"},"host":{"kind":"local","id":"local"},
   "workspace":{"id":"repo-9::/home/dev/orca/workspaces/app/cr01","kind":"folder_or_worktree"},
   "stage":{"worker":"succeeded","dispatch":"completed","detail":"settled","activity":"done"},"outcome":"succeeded",
   "liveness":{"verdict":"live","observedAt":1797001433347,"source":"execution_host"},
   "attention":{"categories":["root_completion"],"requiresAction":false}}}]}
"""

/// `task-list --run run_aaaa00000001 --environment local --full`.
let REC_TASKS = """
{"runId":"run_aaaa00000001","legacyReadOnly":false,"count":3,"tasks":[
 {"id":"task_done","run_id":"run_aaaa00000001","parent_id":null,"created_by_terminal_handle":null,"task_title":"Reply from the card",
  "display_name":"Reply from the card","spec":"# Reply from the card\\n\\n## Why","status":"completed","deps":"[]",
  "result":"{\\"provenance\\":\\"worker_report\\",\\"outcome\\":\\"succeeded\\",\\"messageId\\":\\"msg_1\\",\\"subject\\":\\"PR #21 open\\",\\"body\\":\\"…\\"}",
  "created_at":"2026-12-11 13:58:54","completed_at":"2026-12-11T14:20:03.343Z"},
 {"id":"task_remote","run_id":"run_aaaa00000001","parent_id":null,"task_title":"Render the explainer on the server","display_name":"Render…",
  "spec":"# Render","status":"completed","deps":"[]","result":"{\\"provenance\\":\\"worker_report\\",\\"outcome\\":\\"succeeded\\"}",
  "created_at":"2026-12-11 14:40:27","completed_at":"2026-12-11T15:01:50.000Z"},
 {"id":"task_live","run_id":"run_aaaa00000001","parent_id":null,"task_title":"","display_name":"",
  "spec":"# Runs orchestration view\\n\\nRead the CLI help.","status":"dispatched","deps":"[]","result":null,
  "created_at":"2026-12-11 15:02:57","completed_at":null,"assignee_handle":"structworker_live","dispatch_id":"ctx_local_live"}]}
"""

/// `inbox --run run_aaaa00000001 --limit 50` (concise): one answered question, one waiting, a worker_done.
let REC_INBOX = """
{"messages":[
 {"id":"msg_q2","type":"question","from":"dispatch:ctx_local_live","to":"run:run_aaaa00000001","subject":"Question","handled":false,
  "body":"Hide run_unbound?","payload":{"taskId":"task_live","dispatchId":"ctx_local_live"}},
 {"id":"msg_d1","type":"worker_done","from":"structworker_done","to":"run:run_aaaa00000001","subject":"PR #21 open","handled":true,
  "payload":{"taskId":"task_done","dispatchId":"ctx_local_done"}},
 {"id":"msg_q1","type":"question","from":"ctx_local_done","to":"run:run_aaaa00000001","subject":"Question","handled":true,
  "payload":{"taskId":"task_done","dispatchId":"ctx_local_done"}}]}
"""

/// `inbox … --full`: `payload` is a JSON string there, and `read` / `handled` are numbers.
let REC_INBOX_FULL = """
{"messages":[{"id":"msg_e1","run_id":"run_aaaa00000001","from_handle":"dispatch:ctx_local_live","to_handle":"run:run_aaaa00000001",
 "subject":"Blocked: no signing key","body":"…","type":"escalation","priority":"normal","handled":0,
 "payload":"{\\"taskId\\":\\"task_live\\",\\"dispatchId\\":\\"ctx_local_live\\"}","read":1,"created_at":"2026-12-11T15:10:00Z"}]}
"""

/// `dispatch-show --task task_live --environment local --full` (`result`).
let REC_DISPATCH_SHOW = """
{"dispatch":{"id":"ctx_local_live","run_id":"run_aaaa00000001","task_id":"task_live","assignee_handle":"structworker_live",
 "process_incarnation":"structured:sess-live","status":"dispatched","created_at":"2026-12-11 15:02:57","creator_handle":null,
 "creator_pane_key":null,"assignee_orca_session_id":"sess-live","creator_orca_session_id":"sess-coord","starter_person":"owner"}}
"""

/// `gate-list --run run_aaaa00000001` (concise).
let REC_GATES = """
{"gates":[{"id":"gate_1","taskId":"task_done","status":"resolved","question":"Ship it?"},
          {"id":"gate_2","taskId":"task_live","status":"pending","question":"Keep run_unbound?","options":"[\\"yes\\",\\"no\\"]"}],"runId":"run_aaaa00000001"}
"""
