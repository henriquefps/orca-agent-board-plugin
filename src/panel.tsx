// Agent Board panel: drawn with Orca's components, so it follows Orca's theme. The worker
// (src/worker.ts) builds the board; this file filters and lays it out.
import {
  atom,
  Badge,
  Box,
  Button,
  Callout,
  Code,
  Collapsible,
  EmptyState,
  Grid,
  Heading,
  IconButton,
  Input,
  Link,
  List,
  ListItem,
  plugin,
  read,
  RelativeTime,
  Row,
  Select,
  settings,
  set,
  Skeleton,
  Spinner,
  Stack,
  Switch,
  Tab,
  Tabs,
  Text,
  update,
  type IconName,
  type OrcaNode,
  type PanelContext,
  type Tone
} from 'orca'
import {
  AGENT_FILTERS,
  canCopyPath,
  canMarkRead,
  CARD_ELEMENTS,
  copyPathTooltip,
  cardStatus,
  cardEmphasis,
  childSummary,
  DEFAULT_FILTERS,
  elementsTooltip,
  family,
  filterCounts,
  hiddenCount,
  isLatest,
  listItems,
  markReadTooltip,
  NO_ORCA_SESSION,
  orcaSessionRef,
  parentLineText,
  parentRef,
  projectGroups,
  shows,
  toggleElement,
  treeOf,
  visibleWorkspaces,
  wsLabel,
  type BoardAgent,
  type BoardQuery,
  type BoardSnapshot,
  type CardElement,
  type CardStatus,
  type Family,
  type FilterKey,
  type Filters,
  type HiddenElements,
  type TreeNode,
  type ViewName,
  type VisibleWorkspace
} from './model.ts'
import './protocol.ts'

// -- State ----------------------------------------------------------------------------------------

const snapshot = atom<BoardSnapshot | null>(null)
const loadError = atom<string | null>(null)
const loading = atom(false)
/** "Opening …" while an open runs. */
const opening = atom<string | null>(null)
/**
 * Why the last open failed, until dismissed or the next open succeeds (kept by Orca, so a check
 * scenario can show it).
 */
export type OpenNotice = { tone: 'warning' | 'danger'; text: string }
const openNotice = atom<OpenNotice | null>('openNotice', null, { persist: 'plugin' })
const query = atom('')
/** How many agent cards to draw before "Show more" (Orca refuses renders past 5000 nodes). */
export const PAGE = 60
const limit = atom(PAGE)
const defaultView = atom<ViewName>('list')

/** Null until the person picks a view: then the default view setting decides. */
const view = atom<ViewName | null>('view', null, { persist: 'plugin' })
const filters = atom<Filters>('filters', DEFAULT_FILTERS, { persist: 'plugin' })
const hostFilter = atom('host', '', { persist: 'plugin' })
const closedGroups = atom<Record<string, boolean>>('closedGroups', {}, { persist: 'plugin' })
/** Card elements the person hid, for every card in every view (the rest show). */
const hiddenElements = atom<HiddenElements>('hiddenElements', {}, { persist: 'plugin' })
/** Whether the Card elements section under the header is open. */
const elementsOpen = atom('elementsOpen', false, { persist: 'plugin' })

// The ⋯ actions of one card at a time, by board agent id. Not persisted: a reload closes them.
const actionsFor = atom<string | null>(null)
/** What the last card action said, shown in that card's actions row. */
export type ActionFeedback = {
  agentId: string
  tone: 'success' | 'warning' | 'danger'
  text: string
  /** The text a failed copy could not put on the clipboard, to select by hand. */
  manual?: string
}
const feedback = atom<ActionFeedback | null>(null)
const markingRead = atom<string | null>(null)
/** How long "Copied …" stays. */
export const COPIED_MS = 4_000
let feedbackTimer: ReturnType<typeof setTimeout> | null = null

/** What the panel says when the floating workspace is closed (plugins cannot open it). */
export const FLOATING_CLOSED =
  'The floating workspace is closed. Press ⌘⌥A (Ctrl+Alt+A on Windows/Linux) to open it, then click the chat again.'

const VIEWS: readonly { value: ViewName; label: string }[] = [
  { value: 'list', label: 'List' },
  { value: 'projects', label: 'Projects' },
  { value: 'tree', label: 'Tree' }
]
const isView = (v: unknown): v is ViewName => v === 'list' || v === 'projects' || v === 'tree'
const ALL_HOSTS = '*'

// -- Status look: one per card, most urgent first -------------------------------------------------
// The prototype's four signals per card, with Orca's components and theme tones: a left bar, the
// card surface, a toned icon before the title, and the title weight; plus the status badge.

export type StatusLook = {
  /** Tone of the narrow bar left of the card; null draws none. */
  bar: Tone | null
  /** Card surface: tinted background and/or a toned outline. */
  background: Tone | 'none'
  border: Tone | false
  /** Icon before the title; 'spinner' draws the animated Spinner. */
  icon: IconName | 'spinner'
  iconTone: Tone
  /** Title weight: semibold for anything that wants a look, regular for done. */
  strong: boolean
  /** Badge tone; null draws the label as quiet muted text. */
  badge: Tone | null
}

export const STATUS_LOOK: Record<CardStatus, StatusLook> = {
  waiting: { bar: 'warning', background: 'warning', border: 'warning', icon: 'warning', iconTone: 'warning', strong: true, badge: 'warning' },
  failed: { bar: 'danger', background: 'none', border: 'danger', icon: 'error', iconTone: 'danger', strong: true, badge: 'danger' },
  working: { bar: 'accent', background: 'none', border: false, icon: 'spinner', iconTone: 'accent', strong: true, badge: 'accent' },
  unread: { bar: 'warning', background: 'none', border: false, icon: 'bell', iconTone: 'warning', strong: true, badge: 'warning' },
  done: { bar: null, background: 'none', border: false, icon: 'check', iconTone: 'neutral', strong: false, badge: null }
}

/** Narrowest bar the API draws: a 3 px Box, toned outline over a tone tint, full card height. */
export const BAR_WIDTH = 3

const FILTER_ICON: Record<FilterKey, IconName> = {
  needsMe: 'warning',
  running: 'activity',
  unread: 'bell',
  hideChildren: 'branch',
  hideIdle: 'pause'
}

// -- Data -----------------------------------------------------------------------------------------

async function load(force = false): Promise<void> {
  set(loading, true)
  try {
    const snap = await plugin.request('board.snapshot', { force }, { timeoutMs: 60_000 })
    set(snapshot, snap)
    set(loadError, null)
    const h = read(hostFilter)
    if (h && !snap.hosts.includes(h)) set(hostFilter, '')
  } catch (e) {
    set(loadError, (e as Error).message || 'Could not read Orca')
  } finally {
    set(loading, false)
  }
}

async function open(workspaceId: string, agentId?: string, label?: string): Promise<void> {
  set(opening, `Opening ${label ?? 'workspace'}…`)
  set(openNotice, null)
  try {
    const r = await plugin.request('board.open', agentId ? { workspaceId, agentId } : { workspaceId })
    if (r.ok) {
      if (r.notice) set(openNotice, { tone: 'warning', text: r.notice })
      return
    }
    if (r.code === 'floating-closed') set(openNotice, { tone: 'warning', text: FLOATING_CLOSED })
    else set(openNotice, { tone: 'danger', text: `Could not open ${label ?? 'it'}: ${r.error ?? 'unknown error'}` })
  } catch (e) {
    set(openNotice, { tone: 'danger', text: `Could not open ${label ?? 'it'}: ${(e as Error).message}` })
  } finally {
    set(opening, null)
  }
}

function say(f: ActionFeedback | null, clearAfterMs = 0): void {
  if (feedbackTimer) clearTimeout(feedbackTimer)
  feedbackTimer = null
  set(feedback, f)
  if (f && clearAfterMs) {
    feedbackTimer = setTimeout(() => {
      feedbackTimer = null
      if (read(feedback) === f) set(feedback, null)
    }, clearAfterMs)
  }
}

function toggleActions(agentId: string): void {
  const next = read(actionsFor) === agentId ? null : agentId
  set(actionsFor, next)
  if (read(feedback)?.agentId !== next) say(null)
}

async function copy(agentId: string, text: string, what: string): Promise<void> {
  try {
    const r = await plugin.request('board.copy', { text })
    if (r.ok) return say({ agentId, tone: 'success', text: `Copied ${text}` }, COPIED_MS)
    say({ agentId, tone: 'warning', text: `Could not copy the ${what} (${r.error}). Select it here and copy it:`, manual: text })
  } catch (e) {
    say({ agentId, tone: 'warning', text: `Could not copy the ${what} (${(e as Error).message}). Select it here and copy it:`, manual: text })
  }
}

async function markRead(agentId: string, workspaceId: string, where: string): Promise<void> {
  set(markingRead, agentId)
  try {
    const r = await plugin.request('board.markRead', { workspaceId })
    if (!r.ok) return say({ agentId, tone: 'danger', text: `Could not mark ${where} read: ${r.error ?? 'unknown error'}` })
    say({ agentId, tone: 'success', text: `Marked ${where} read` }, COPIED_MS)
    await load(true)
  } catch (e) {
    say({ agentId, tone: 'danger', text: `Could not mark ${where} read: ${(e as Error).message}` })
  } finally {
    set(markingRead, null)
  }
}

export function setup(ctx: PanelContext): void {
  ctx.signal.addEventListener('abort', () => {
    if (feedbackTimer) clearTimeout(feedbackTimer)
    feedbackTimer = null
  })
  ctx.subscriptions.push(plugin.on('board.changed', () => void load()))
  ctx.subscriptions.push(
    settings.onDidChange(({ key }) => {
      if (key !== 'defaultView') return
      void settings.get('defaultView').then((v) => {
        if (!isView(v)) return
        set(defaultView, v)
        set(view, v)
      })
    })
  )
  void settings
    .get()
    .then((s) => {
      if (isView(s.defaultView)) set(defaultView, s.defaultView)
      const seconds = typeof s.pollSeconds === 'number' ? Math.min(600, Math.max(5, s.pollSeconds)) : 15
      // Poll only while the panel shows; events from the worker refresh it in between.
      const timer = setInterval(() => {
        if (read(ctx.visible) && !read(loading)) void load()
      }, seconds * 1000)
      ctx.signal.addEventListener('abort', () => clearInterval(timer))
    })
    .catch(() => undefined)
  void load()
}

// -- Pieces ---------------------------------------------------------------------------------------

const plural = (n: number, one: string, many: string): string => `${n} ${n === 1 ? one : many}`

function ChildBadges({ fam, w }: { fam: Family; w: VisibleWorkspace }): OrcaNode {
  const s = childSummary(fam, w)
  if (!s.count) return null
  return [
    <Text key="n" size="xs" muted>{plural(s.count, 'child', 'children')}</Text>,
    s.waiting ? <Badge key="w" tone="warning">{s.waiting === 1 ? '1 child needs you' : `${s.waiting} children need you`}</Badge> : null,
    s.failed ? <Badge key="f" tone="danger">{`${s.failed} failed`}</Badge> : null,
    s.working ? (
      <Row key="r" gap="xs" align="center">
        <Spinner label="Children running" labelHidden />
        <Badge tone="accent">{`${s.working} running`}</Badge>
      </Row>
    ) : null,
    s.unread ? <Badge key="u" tone="warning">{`${s.unread} unread`}</Badge> : null
  ]
}

function StatusIcon({ look, label, onPress }: { look: StatusLook; label: string; onPress: () => void }): OrcaNode {
  if (look.icon === 'spinner') return <Spinner label={label} labelHidden />
  return <IconButton icon={look.icon} label={label} tooltip={label} variant="ghost" tone={look.iconTone} size="xs" onPress={onPress} />
}

/** Text only: the card's one status icon sits beside the title. */
function StatusBadge({ look, label }: { look: StatusLook; label: string }): OrcaNode {
  if (!look.badge) return <Text size="xs" muted>{label}</Text>
  return <Badge tone={look.badge}>{label}</Badge>
}

/** Under a child card's chips: whose child it is. Pressing it opens the parent. */
function ParentLine({ snap, fam, w }: { snap: BoardSnapshot; fam: Family; w: VisibleWorkspace }): OrcaNode {
  const r = parentRef(snap, fam, w)
  if (!r) return null
  const parent = r.parent
  return (
    <Box paddingX="sm">
      <Text size="xs" muted truncate>
        <Link onPress={() => open(parent.id, parent.agents[0]?.id, r.label)}>{parentLineText(r)}</Link>
      </Text>
    </Box>
  )
}

/** The meta row's text: agent kind, time, subagents, terminal tag; only the ones shown. */
function metaText(a: BoardAgent, hidden: HiddenElements): OrcaNode {
  const parts: OrcaNode[] = []
  if (shows(hidden, 'agent')) parts.push(a.agent ?? 'agent')
  if (shows(hidden, 'time')) parts.push(<RelativeTime key="t" at={a.updatedAt} format="short" muted />)
  if (shows(hidden, 'subagents') && a.subagents) parts.push(plural(a.subagents, 'subagent', 'subagents'))
  if (shows(hidden, 'terminal') && a.kind === 'terminal') parts.push('terminal')
  if (!parts.length) return null
  return <Text size="xs" muted>{parts.flatMap((p, i) => (i ? [' · ', p] : [p]))}</Text>
}

/** The ⋯ row at the bottom of a card: copy the Orca session id, mark the workspace read, copy its path. */
function CardActions({ a, w, where }: { a: BoardAgent; w: VisibleWorkspace; where: string }): OrcaNode {
  const ref = orcaSessionRef(a)
  const f = read(feedback)
  const mine = f?.agentId === a.id ? f : null
  const busy = read(markingRead) === a.id
  return (
    <Box paddingX="sm" paddingY="xs" gap="xs">
      <Row gap="xs" wrap align="center">
        <Button
          size="xs"
          variant="outline"
          icon="copy"
          tooltip={ref ? `Copies ${ref}` : NO_ORCA_SESSION}
          disabled={!ref}
          onPress={() => (ref ? copy(a.id, ref, 'Orca session id') : undefined)}
        >
          Copy Orca session id
        </Button>
        {canMarkRead(a, w) ? (
          <Button size="xs" variant="outline" icon="check" tooltip={markReadTooltip(where)} disabled={busy} onPress={() => markRead(a.id, w.id, where)}>
            {busy ? 'Marking read…' : 'Mark workspace as read'}
          </Button>
        ) : null}
        {canCopyPath(w) ? (
          <Button size="xs" variant="outline" icon="folder" tooltip={copyPathTooltip(w)} onPress={() => copy(a.id, w.path, 'workspace path')}>
            Copy workspace path
          </Button>
        ) : null}
      </Row>
      {ref ? null : <Text size="xs" muted>{`${NO_ORCA_SESSION}.`}</Text>}
      {mine ? (
        <Stack gap="xs">
          <Text size="xs" tone={mine.tone} truncate={!mine.manual}>{mine.text}</Text>
          {mine.manual ? <Code block>{mine.manual}</Code> : null}
        </Stack>
      ) : null}
    </Box>
  )
}

function AgentCard({ snap, fam, a, w }: { snap: BoardSnapshot; fam: Family; a: BoardAgent; w: VisibleWorkspace }): OrcaNode {
  const hidden = read(hiddenElements)
  const on = (key: CardElement) => shows(hidden, key)
  const own = cardStatus(a, w)
  const look = STATUS_LOOK[cardEmphasis(fam, a, w)]
  // The badge keeps the card's own status; a waiting child shows in the children summary.
  const badgeLook = STATUS_LOOK[own.status]
  const title = a.title || a.prompt || '(untitled)'
  const where = wsLabel(snap, w)
  const press = () => open(w.id, a.id, where)
  const message = on('reply') ? (a.last ? { who: 'Agent:', text: a.last } : a.prompt ? { who: 'You:', text: a.prompt } : null) : null
  // Plain Badges, so the chip line is part of the card's press (its own pressable item: the
  // status icon beside the title is an IconButton, which a pressable ListItem cannot hold).
  const chips = [on('project') ? <Badge key="p">{where}</Badge> : null, on('host') ? <Badge key="h">{w.host}</Badge> : null].filter(Boolean)
  const status = on('status') ? <StatusBadge look={badgeLook} label={own.label} /> : null
  const children = on('children') && isLatest(a, w) ? <ChildBadges fam={fam} w={w} /> : null
  // Called, not drawn as <MetaText />, so an all-hidden meta text is null and the row collapses.
  const meta = metaText(a, hidden)
  const metaRow = status || (children && childSummary(fam, w).count) || meta
  const actionsOpen = read(actionsFor) === a.id
  return (
    <Box key={a.id} direction="row" align="stretch" gap="xs" border={look.border} background={look.background} radius="md">
      {look.bar ? <Box width={BAR_WIDTH} shrink={false} border={look.bar} background={look.bar} radius="full" /> : null}
      <Box grow gap="none">
        {/* Project and host first (the user's wireframe; Card elements can hide them), then the icon beside the title. */}
        {chips.length ? (
          <List label={`${title}: where`}>
            <ListItem onPress={press}>
              <Row gap="xs" wrap align="center">{chips}</Row>
            </ListItem>
          </List>
        ) : null}
        {on('parent') ? <ParentLine snap={snap} fam={fam} w={w} /> : null}
        <Box direction="row" align="start">
          {/* Outside the ListItem: a pressable ListItem cannot hold an IconButton. */}
          <Box shrink={false} paddingX="xs" paddingY="xs">
            <StatusIcon look={look} label={own.label} onPress={press} />
          </Box>
          <Box grow>
            <List label={title}>
              <ListItem onPress={press}>
                <Stack gap="xs">
                  <Text weight={look.strong ? 'semibold' : 'regular'} truncate>
                    {title}
                  </Text>
                  {message ? (
                    <Text size="sm" muted>
                      <Text size="sm" weight={look.strong ? 'medium' : 'regular'} muted={!look.strong}>{message.who}</Text> {message.text.length > 180 ? `${message.text.slice(0, 179)}…` : message.text}
                    </Text>
                  ) : null}
                  {metaRow ? (
                    <Row gap="xs" wrap align="center">
                      {status}
                      {children}
                      {meta}
                    </Row>
                  ) : null}
                </Stack>
              </ListItem>
            </List>
          </Box>
          {/* Outside the ListItem too: it shows the card's actions and never opens the agent. */}
          <Box shrink={false} paddingX="xs" paddingY="xs">
            <IconButton
              icon="more"
              label="Actions"
              tooltip="Actions"
              variant={actionsOpen ? 'solid' : 'ghost'}
              size="xs"
              onPress={() => toggleActions(a.id)}
            />
          </Box>
        </Box>
        {actionsOpen ? <CardActions a={a} w={w} where={where} /> : null}
      </Box>
    </Box>
  )
}

function WorkspaceBlock({ snap, fam, node, showProject, budget }: { snap: BoardSnapshot; fam: Family; node: TreeNode; showProject: boolean; budget: { left: number } }): OrcaNode {
  const w = node.ws
  const name = w.floating ? 'Floating workspace' : showProject ? wsLabel(snap, w) : w.name
  const agents = w.agents.slice(0, Math.max(0, budget.left))
  budget.left -= agents.length
  return (
    <Box key={w.id} direction="row">
      {node.depth ? <Box width={Math.min(node.depth, 6) * 14} shrink={false} /> : null}
      <Box grow gap="xs">
        <List label={name}>
          <ListItem icon={w.floating ? 'layers' : w.isMain ? 'folder' : 'branch'} onPress={() => open(w.id, undefined, name)}>
            <Row gap="xs" align="center" wrap>
              <Text weight="medium" truncate>{name}</Text>
              <Badge>{w.host}</Badge>
              {w.unread ? <Badge tone="warning">unread</Badge> : null}
              {w.kanban && w.kanban !== 'in-progress' ? <Badge>{w.kanban}</Badge> : null}
              {w.pinned ? <Badge>pinned</Badge> : null}
              <Text size="xs" muted><RelativeTime at={w.lastAt} format="short" muted /></Text>
            </Row>
          </ListItem>
        </List>
        {node.foreignParent ? <Text size="xs" muted>{`↳ child of ${node.foreignParent}`}</Text> : null}
        {w.prs.length ? (
          <Row gap="sm" wrap>
            {w.prs.map((p) => <Link key={p.url} href={p.url}>{`#${p.number}`}</Link>)}
          </Row>
        ) : null}
        {agents.length ? agents.map((a) => <AgentCard snap={snap} fam={fam} a={a} w={w} />) : w.allAgents.length ? null : <Text size="xs" muted>no open agent</Text>}
      </Box>
    </Box>
  )
}

function FilterChips({ snap, fam, q }: { snap: BoardSnapshot | null; fam: Family | null; q: BoardQuery }): OrcaNode {
  const counts = snap && fam ? filterCounts(snap, fam, q) : null
  const toggle = (key: FilterKey) => () => update(filters, (f) => ({ ...f, [key]: !f[key] }))
  const chips: { key: FilterKey; label: string }[] = [
    ...AGENT_FILTERS.map((x) => ({ key: x.key, label: counts ? `${x.label} ${counts[x.key]}` : x.label })),
    ...(q.view === 'list' ? [{ key: 'hideChildren' as const, label: 'Hide children' }] : []),
    { key: 'hideIdle', label: 'Hide idle' }
  ]
  return (
    <Row gap="xs" wrap>
      {chips.map((c) => (
        <Button
          key={c.key}
          size="xs"
          variant={q.filters[c.key] ? 'solid' : 'outline'}
          tone={q.filters[c.key] ? 'accent' : 'neutral'}
          icon={FILTER_ICON[c.key]}
          onPress={toggle(c.key)}
        >
          {c.label}
        </Button>
      ))}
    </Row>
  )
}

function Board({ snap, q }: { snap: BoardSnapshot; q: BoardQuery }): OrcaNode {
  const fam = family(snap.workspaces)
  const ws = visibleWorkspaces(snap, fam, q)
  const agentCount = ws.reduce((n, w) => n + w.agents.length, 0)
  const budget = { left: read(limit) }
  let body: OrcaNode
  if (q.view === 'list') {
    const items = listItems(ws)
    body = (
      <Stack gap="xs">
        {items.slice(0, budget.left).map(({ agent, ws: w }) => <AgentCard snap={snap} fam={fam} a={agent} w={w} />)}
      </Stack>
    )
    budget.left -= items.length
  } else if (q.view === 'tree') {
    body = (
      <Stack gap="sm">
        {treeOf(snap, fam, ws).map((node) => (budget.left > 0 ? <WorkspaceBlock snap={snap} fam={fam} node={node} showProject budget={budget} /> : null))}
      </Stack>
    )
  } else {
    const closed = read(closedGroups)
    body = (
      <Stack gap="xs">
        {projectGroups(snap, fam, ws).map((g) => (
          <Collapsible
            key={g.key}
            title={g.name}
            description={[g.hosts.join(', '), plural(g.nodes.length, 'workspace', 'workspaces'), g.attention ? `${g.attention} need${g.attention === 1 ? 's' : ''} you` : ''].filter(Boolean).join(' · ')}
            open={!closed[g.key]}
            onChange={(isOpen) => update(closedGroups, (c) => ({ ...c, [g.key]: !isOpen }))}
          >
            <Stack gap="sm">
              {g.nodes.map((node) => (budget.left > 0 ? <WorkspaceBlock snap={snap} fam={fam} node={node} showProject={false} budget={budget} /> : null))}
            </Stack>
          </Collapsible>
        ))}
      </Stack>
    )
  }
  return (
    <Stack gap="sm">
      <Row justify="between">
        <Text size="xs" muted>{`${plural(agentCount, 'agent', 'agents')} · ${plural(ws.length, 'workspace', 'workspaces')}`}</Text>
        <Text size="xs" muted>last activity</Text>
      </Row>
      {ws.length ? body : <EmptyState icon="filter" title="Nothing matches these filters." />}
      {budget.left < 0 ? (
        <Button variant="ghost" size="sm" onPress={() => update(limit, (n) => n + PAGE)}>
          Show more
        </Button>
      ) : null}
    </Stack>
  )
}

/** Under the header: one switch per card element, Show all, and Done. */
function ElementsSection({ hidden }: { hidden: HiddenElements }): OrcaNode {
  const n = hiddenCount(hidden)
  return (
    <Box border radius="md" padding="sm" gap="sm">
      <Row justify="between" align="center">
        <Text size="sm" weight="medium">{n ? `Card elements · ${n} hidden` : 'Card elements'}</Text>
        <Row gap="xs" align="center">
          <Button size="xs" variant="ghost" disabled={!n} onPress={() => set(hiddenElements, {})}>
            Show all
          </Button>
          <IconButton icon="close" label="Close card elements" tooltip="Done" variant="ghost" size="xs" onPress={() => set(elementsOpen, false)} />
        </Row>
      </Row>
      <Grid columns={2} minItemWidth="sm" gap="xs">
        {CARD_ELEMENTS.map((e) => (
          <Switch key={e.key} label={e.label} checked={shows(hidden, e.key)} onChange={(v) => update(hiddenElements, (h) => toggleElement(h, e.key, v))} />
        ))}
      </Grid>
      <Text size="xs" muted>The status icon, the coloured bar and the title always show.</Text>
    </Box>
  )
}

export default function Panel(): OrcaNode {
  const snap = read(snapshot)
  const q: BoardQuery = {
    view: read(view) ?? read(defaultView),
    host: read(hostFilter),
    q: read(query),
    filters: { ...DEFAULT_FILTERS, ...read(filters) }
  }
  const fam = snap ? family(snap.workspaces) : null
  const err = read(loadError)
  const busy = read(opening)
  const notice = read(openNotice)
  const hostOptions = [{ value: ALL_HOSTS, label: 'All hosts' }, ...(snap?.hosts ?? []).map((h) => ({ value: h, label: h }))]
  const hidden = read(hiddenElements)
  const elementsShown = read(elementsOpen)
  const content = (
    <Stack gap="sm">
      <Input
        label="Search"
        labelHidden
        type="search"
        placeholder="Search agents, projects or messages"
        value={q.q}
        onChange={(v) => {
          set(query, v)
          set(limit, PAGE)
        }}
      />
      <FilterChips snap={snap} fam={fam} q={q} />
      {snap ? <Board snap={snap} q={q} /> : err ? null : <Skeleton lines={6} label="Loading agents" />}
    </Stack>
  )
  return (
    <Stack gap="sm">
      <Row justify="between" align="center">
        <Row gap="xs" align="center">
          <Heading level={3}>Agent Board</Heading>
          {read(loading) ? <Spinner label="Updating" labelHidden /> : snap ? <Text size="xs" muted>updated <RelativeTime at={snap.at} format="short" muted /></Text> : null}
        </Row>
        <Row gap="xs" align="center">
          <Select
            label="Host"
            labelHidden
            value={q.host || ALL_HOSTS}
            options={hostOptions}
            onChange={(v) => set(hostFilter, v === ALL_HOSTS ? '' : v)}
          />
          <IconButton
            icon="layers"
            label="Card elements"
            tooltip={elementsTooltip(hidden)}
            variant={elementsShown ? 'solid' : 'ghost'}
            tone={hiddenCount(hidden) ? 'accent' : 'neutral'}
            onPress={() => update(elementsOpen, (o) => !o)}
          />
          <IconButton icon="refresh" label="Refresh" onPress={() => load(true)} />
        </Row>
      </Row>
      {elementsShown ? <ElementsSection hidden={hidden} /> : null}
      {err ? <Callout tone="danger" title="Could not read Orca">{err}</Callout> : null}
      {snap?.notices.map((n) => <Callout key={n} tone="warning" icon="info">{n}</Callout>)}
      {snap?.errors.length ? <Callout tone="danger" title="Some hosts could not be read">{snap.errors.join('\n')}</Callout> : null}
      {busy ? <Text size="xs" muted>{busy}</Text> : null}
      {notice ? (
        <Callout tone={notice.tone} icon={notice.tone === 'danger' ? 'error' : 'info'}>
          <Row justify="between" align="start" gap="xs">
            <Text size="sm">{notice.text}</Text>
            <IconButton icon="close" label="Dismiss" tooltip="Dismiss" variant="ghost" size="xs" onPress={() => set(openNotice, null)} />
          </Row>
        </Callout>
      ) : null}
      <Tabs
        label="View"
        value={q.view}
        onChange={(v) => {
          if (!isView(v)) return
          set(view, v)
          set(limit, PAGE)
        }}
      >
        {VIEWS.map((v) => (
          <Tab key={v.value} value={v.value} label={v.label}>
            {v.value === q.view ? content : null}
          </Tab>
        ))}
      </Tabs>
    </Stack>
  )
}
