import test from 'node:test'
import assert from 'node:assert/strict'
import SortableController from '../../app/javascript/controllers/sortable_controller.js'

test('move submissions use the current page of each independently updated shelf', () => {
  const shelves = ['read', 'reading', 'want_to_read'].map(shelfSlug => ({
    dataset: { shelfSlug, shelfPage: '1' }
  }))
  const element = { closest: () => ({ querySelectorAll: () => shelves }) }
  const controller = new SortableController({ scope: { element } })
  const formData = new FormData()
  formData.set('read_page', '1')
  formData.set('slug', 'reading')

  shelves[0].dataset.shelfPage = '2'
  shelves[1].dataset.shelfPage = '3'
  controller.preservePages({ formData })

  assert.deepEqual(formData.getAll('read_page'), ['2'])
  assert.equal(formData.get('reading_page'), '3')
  assert.equal(formData.get('want_to_read_page'), '1')
  assert.equal(formData.get('slug'), 'reading')
})

function dragFixture(t) {
  const previous = globalThis.document
  t.after(() => { globalThis.document = previous })
  const alerts = []
  globalThis.document = Object.assign(new EventTarget(), {
    body: { dataset: {} },
    querySelectorAll: () => [],
    createElement: () => ({ dataset: {}, setAttribute(name, value) { this[name] = value } }),
    getElementById: id => id === 'flash' && { prepend: element => alerts.push(element) }
  })

  const sections = { dataset: {}, isConnected: true }
  const element = { closest: () => sections }
  const controller = new SortableController({ scope: { element } })
  function shelf(children) {
    return {
      dataset: {}, isConnected: true, children,
      classList: { toggle: (_, empty) => { children.empty = empty } },
      querySelector: selector => selector === '.books__item' ? children[0] ?? null : null,
      insertBefore(item, next) {
        item.parentNode.children.splice(item.parentNode.children.indexOf(item), 1)
        children.splice(next ? children.indexOf(next) : children.length, 0, item)
        item.parentNode = this
      }
    }
  }
  const from = shelf([{}, {}])
  const item = {}
  const to = shelf([item])
  item.parentNode = to
  return { controller, event: { from, to, item, oldIndex: 1 }, sections, alerts }
}

for (const [reason, saveMove] of [
  ['network failure', async () => { throw new TypeError('Failed to fetch') }],
  ['server error', async () => ({ ok: false, isTurboStream: false })],
  ['redirect to HTML login', async () => ({ ok: true, isTurboStream: false })]
]) {
  test('a ' + reason + ' restores the original position and announces the failed move', async t => {
    const { controller, event, sections, alerts } = dragFixture(t)
    controller.saveMove = saveMove
    await controller.end(event)
    assert.equal(event.from.children[1], event.item)
    assert.equal(event.to.children.empty, true)
    assert.equal(sections.dataset.movingBook, undefined)
    assert.equal(alerts[0].role, 'alert')
    assert.match(alerts[0].textContent, /try again/)
  })
}

test('a pending move blocks another drag until the stream confirms the move', async t => {
  const { controller, event, sections, alerts } = dragFixture(t)
  let confirm
  controller.saveMove = () => new Promise(resolve => { confirm = resolve })
  const pending = controller.end(event)
  assert.equal(controller.move(event), false)
  confirm({ ok: true, isTurboStream: true })
  await pending
  assert.equal(sections.dataset.movingBook, undefined)
  assert.equal(event.item.parentNode, event.to)
  assert.equal(alerts.length, 0)
})

test('dropping on the original shelf never submits a move', async t => {
  const { controller, event, alerts } = dragFixture(t)
  let requests = 0
  controller.saveMove = () => { requests++ }
  await controller.end({ ...event, from: event.to })
  assert.equal(requests, 0)
  assert.equal(alerts.length, 0)
})

test('Turbo snapshots omit the unconfirmed move and the pending drag flag', async t => {
  const { controller, event, sections, alerts } = dragFixture(t)
  let confirm
  controller.saveMove = () => new Promise(resolve => { confirm = resolve })
  const pending = controller.end(event)
  document.dispatchEvent(new Event('turbo:before-cache'))
  assert.equal(event.from.children[1], event.item)
  assert.equal(sections.dataset.movingBook, undefined)
  sections.isConnected = false
  confirm({ ok: false })
  await pending
  assert.equal(alerts.length, 0)
})
