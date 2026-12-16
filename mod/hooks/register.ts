import type { EngineInterface, Register } from 'claude-code'

// Tells the ClaudeTouchBar app which reply Claude Code is suggesting, and whether it is
// still on offer. Every event passes through unchanged. What you type is compared with the
// suggestion here and never sent anywhere.

const RELAY = ['/bin/sh', '-c', 'exec "$HOME/.claudetouchbar/relay.sh"']

let offered: string | undefined // the suggestion, while it can still be taken
let told = '' // what the app last heard, so it hears each change once

export const register: Register = on => {
  on('prompt.suggest', async ($, e, next) => {
    const shown = await next(e)
    if (shown.isShown) {
      offered = e.text
      told = 'offer'
      void tell($, 'ReplySuggested', e.text)
    }
    return shown
  })

  on('prompt.edit', async ($, e, next) => {
    const box = await next(e)
    boxNow($, box.text)
    return box
  })

  on('prompt.change', ($, e, next) => {
    boxNow($, e.text)
    return next(e)
  })

  on('prompt.submit', ($, e, next) => {
    offered = undefined
    return next(e)
  })
}

function boxNow($: EngineInterface, text: string) {
  if (offered === undefined) return
  const state = text === '' ? 'offer' : text === offered ? 'taken' : 'gone'
  if (state === told) return
  told = state
  if (state === 'offer') void tell($, 'ReplySuggested', offered)
  if (state === 'taken') void tell($, 'ReplyTaken')
  if (state === 'gone') void tell($, 'ReplyGone')
}

async function tell($: EngineInterface, name: string, text?: string) {
  try {
    const event = { hook_event_name: name, session_id: await $.session.id(), text }
    await $.process.run(RELAY, { stdin: JSON.stringify(event), timeoutMs: 5000 })
  } catch {
    // The Touch Bar app is optional: never let it disturb the session.
  }
}
