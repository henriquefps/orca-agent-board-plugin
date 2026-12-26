import assert from 'node:assert/strict'
import test from 'node:test'
import { endLabel } from './silence.js'

test('the hour a silence ends: the phone\'s format, the day when it is not today, the date a week away', () => {
  const now = new Date(2026, 11, 26, 13, 30).getTime(), at = (d, h, m) => new Date(2026, 11, d, h, m).getTime()
  assert.equal(endLabel(at(26, 15, 30), now, 'en', 'h23'), '15:30')
  assert.equal(endLabel(at(26, 15, 30), now, 'en', 'h12').replace(/\s/g, ' '), '3:30 PM')
  assert.equal(endLabel(at(27, 8, 0), now, 'en', 'h23'), 'Sunday, 08:00')
  assert.equal(endLabel(at(27, 8, 0), now, 'pt-BR', 'h23'), 'domingo, 08:00')
  assert.match(endLabel(at(33, 8, 0), now, 'en', 'h23'), /Jan 2, 08:00$/)
})
