// Execute a product-owned query inside a fresh server group. The pinned service
// spec is a hashed example input alongside the exact program being executed.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { withServices } from './services.mjs'
import { sources, makeRecord, verifyRecord } from './record.mjs'

export async function captureServiceExample(root, session, task) {
  const inputs = sources(root, task)
  const spec = JSON.parse(inputs.find(input => input.mount === 'src/instance.json').text)
  const { refs, services, runtime, client = runtime } = spec
  const imageRef = refs[services[runtime].image]
  const image = await session.inspect(imageRef)
  const capturedAt = new Date().toISOString()
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'teaching-service-'))
  try {
    for (const { mount, text } of inputs) {
      const file = path.join(dir, mount)
      fs.mkdirSync(path.dirname(file), { recursive: true })
      fs.writeFileSync(file, text, { flag: 'wx' })
    }
    const record = await withServices(session, { root: dir, refs, services }, async stack => {
      const run = (name, argv, input) => {
        const start = Date.now()
        const result = stack.exec(name, argv, { timeout: 180_000, input })
        return { ...result, timeMs: Date.now() - start }
      }
      try {
        await stack.start(runtime)
        if (client !== runtime) await stack.start(client)
        if (services[runtime].health) await stack.ready(runtime, spec.timeoutMs ?? 180_000)
        if (spec.probe) {
          const limit = Date.now() + (spec.timeoutMs ?? 180_000)
          let last
          while (Date.now() < limit) {
            last = stack.exec(client, spec.probe, { allowFailure: true, timeout: 30_000 })
            if (last.exitCode === 0) break
            if (!stack.inspect(runtime)?.State.Running) throw new Error('Server exited while starting')
            await delay(2000)
          }
          assert.equal(last?.exitCode, 0, 'Readiness check failed: ' + last?.stderr.slice(-450))
        }
        const versionResult = run(runtime, task.versionArgv)
        task.assertVersion((versionResult.stdout + '\n' + versionResult.stderr).trim())
        const programResult = run(client, task.argv, spec.stdin ? inputs[0].text : undefined)
        return makeRecord(task, inputs, {
          origin: session.origin, imageRef, imageId: image.id, capturedAt, versionResult, programResult,
        })
      } catch (error) {
        if (stack.inspect(runtime)) console.error(stack.logs(runtime, 18).slice(-1500))
        throw error
      }
    })
    verifyRecord(root, task, record)
    return record
  } finally { fs.rmSync(dir, { force: true, recursive: true }) }
}
