import assert from 'node:assert/strict'
import { test } from 'node:test'
import { format, machinesLabel, mobileOfWorkspace, orcaUrl, parseHostId, releaseVelocity, sheetOffset, sheetProgress, sheetRelease, shortCount } from './lib.js'

test('format', () => {
  assert.equal(format('%d of %d selected', [2, 5]), '2 of 5 selected')
  assert.equal(format('Zoom %d%%', [110]), 'Zoom 110%')
  assert.equal(format('%2$@ em %1$@', ['a', 'b']), 'b em a')
})

test('parseHostId', () => {
  assert.equal(parseHostId(' host-1765432109876 '), 'host-1765432109876')
  assert.equal(parseHostId('orca://h/host-17654/session/x%3A%3A%2Fp'), 'host-17654')
  assert.equal(parseHostId('orca://h/host-1'), 'host-1')
  assert.equal(parseHostId('host 1'), null)
  assert.equal(parseHostId('javascript:alert(1)'), null)
  assert.equal(parseHostId(''), null)
})

test('orcaUrl', () => {
  const m = { machine: 'Mac Mini', worktreeId: 'repo1::/Users/me/src/web', paneKey: 'structured-agent-session-s1:0b1c2d3e-0000-4000-a000-000000000000' }
  assert.equal(orcaUrl(m, {}), null)
  const u = new URL(orcaUrl(m, { 'Mac Mini': 'host-42' }, 36 ** 3))
  assert.equal(u.protocol, 'orca:')
  assert.equal(u.host, 'h')
  assert.equal(u.pathname, '/host-42/session/repo1%3A%3A%2FUsers%2Fme%2Fsrc%2Fweb')
  assert.equal(u.searchParams.get('paneKey'), m.paneKey)
  assert.equal(u.searchParams.get('paneIntent'), '1000-1')
  assert.equal(u.searchParams.get('standalone'), '1')
  assert.ok(!orcaUrl({ ...m, paneKey: undefined }, { 'Mac Mini': 'host-42' }).includes('paneKey'))
  // A bot's home: the bot link without a host id, the exact chat with one.
  const bot = { ...m, botId: 'c742c370-8ecc-4b2d' }
  assert.equal(orcaUrl(bot, {}), 'orca://bot/c742c370-8ecc-4b2d')
  assert.ok(orcaUrl(bot, { 'Mac Mini': 'host-42' }).startsWith('orca://h/host-42/session/'))
})

test('mobileOfWorkspace', () => {
  assert.deepEqual(mobileOfWorkspace('Winboat|r::C:\\src|x'), { machine: 'Winboat', worktreeId: 'r::C:\\src|x' })
  assert.equal(mobileOfWorkspace('nobar'), null)
})

test('sheetRelease: distance or flick', () => {
  assert.equal(sheetRelease({ offset: 240, velocity: 0.1, height: 400 }), 'dismiss')   // 60%
  assert.equal(sheetRelease({ offset: 60, velocity: 0.1, height: 400 }), 'snap')       // 15%
  assert.equal(sheetRelease({ offset: 60, velocity: 0.9, height: 400 }), 'dismiss')    // fast 15%
  assert.equal(sheetRelease({ offset: 6, velocity: 2, height: 400 }), 'snap')          // a twitch is no flick
  assert.equal(sheetRelease({ offset: -80, velocity: -2, height: 400 }), 'snap')       // never upward
  assert.equal(sheetRelease({ offset: 160, velocity: 0, height: 400 }), 'dismiss')     // exactly 40%
})

test('sheetOffset and sheetProgress', () => {
  assert.equal(sheetOffset(100), 100)
  assert.equal(sheetOffset(-100), -20)
  assert.equal(sheetProgress(200, 400), 0.5)
  assert.equal(sheetProgress(-30, 400), 0)
  assert.equal(sheetProgress(900, 400), 1)
  assert.equal(sheetProgress(10, 0), 0)
})

test('releaseVelocity uses the last 100 ms', () => {
  assert.equal(releaseVelocity([]), 0)
  assert.equal(releaseVelocity([{ p: 0, t: 0 }, { p: 50, t: 50 }, { p: 150, t: 100 }]), 1.5)
  assert.equal(releaseVelocity([{ p: 0, t: 0 }, { p: 200, t: 20 }, { p: 200, t: 400 }]), 0)  // rested before lifting
})

test('machinesLabel and shortCount', () => {
  const c = (n) => `${n} machines`
  assert.equal(machinesLabel(['Local'], c), 'Local')
  assert.equal(machinesLabel(['A', 'B', 'C'], c), '3 machines')
  assert.equal(machinesLabel([], c), '')
  assert.equal(shortCount(9), '9')
  assert.equal(shortCount(1200), '99+')
})
