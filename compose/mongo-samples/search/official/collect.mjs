import assert from 'node:assert/strict'
import { createSession, publish } from '../../../../scripts/examples/collect.mjs'
import { evidencePath } from '../../../../scripts/examples/record.mjs'
import { captureServiceExample } from '../../../../scripts/examples/service-example.mjs'
import { root, task, verifyInputs, officialEvidence } from './evidence.mjs'

const [archive] = process.argv.slice(2)
assert(archive && process.argv.length === 3, 'Supply the path to the pinned official sampledata.archive')
verifyInputs()
const session = await createSession(root, 'podman')
assert(!session.origin.sourceDirty && !session.origin.toolDirty)
const record = await captureServiceExample(root, session, task, { archive })
publish(new Map([[evidencePath(root, task), JSON.stringify(record, null, 2) + '\n']]))
console.log(JSON.stringify(officialEvidence(), null, 2))
