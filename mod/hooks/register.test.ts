import { expect, test } from 'claude-code/testing'

test('the app hears each change to the suggestion once, and never what was typed', async ($, on) => {
  const sent: string[] = []
  on('process.run', (_, e) => {
    sent.push(String(e.init?.stdin ?? (e as { stdin?: string }).stdin))
    return { value: { exitCode: 0, stdout: '', stderr: '' } }
  })
  on('session.id', () => ({ value: 's1' }))
  on('prompt.suggest', () => ({ isShown: true }))
  on('prompt.edit', (_, e) => ({ text: e.text + e.inputText, cursor: 0 }))
  on('prompt.change', (_, e) => ({ text: e.text }))
  on('prompt.submit', (_, e) => ({ text: e.text }))

  const change = (text: string) => $.prompt.change({ text, cursor: 0, origin: { kind: 'engine' } })
  const settle = async () => { for (let i = 0; i < 20; i++) await Promise.resolve() }

  await $.prompt.suggest({ text: 'commit and push' })
  await change('my secret draft')
  await change('my secret draft, longer')
  await change('')
  await change('commit and push')
  await settle()

  const events = sent.map(s => JSON.parse(s) as { hook_event_name: string; text?: string; session_id: string })
  expect(events.map(e => e.hook_event_name)).toEqual(['ReplySuggested', 'ReplyGone', 'ReplySuggested', 'ReplyTaken'])
  expect(events[0]?.text).toBe('commit and push')
  expect(events[0]?.session_id).toBe('s1')
  expect(sent.join().includes('secret')).toBe(false)
})
