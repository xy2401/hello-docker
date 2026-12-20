import assert from 'node:assert/strict'
import { createSession, publish } from '../../../scripts/examples/collect.mjs'
import { evidencePath } from '../../../scripts/examples/record.mjs'
import { captureServiceExample } from '../../../scripts/examples/service-example.mjs'
import { root, task, verifyInputs, searchEvidence } from './evidence.mjs'

verifyInputs()
const session = await createSession(root, 'podman')
assert(!session.origin.sourceDirty && !session.origin.toolDirty)
const record = await captureServiceExample(root, session, task)
publish(new Map([[evidencePath(root, task), JSON.stringify(record, null, 2) + '\n']]))
console.log(searchEvidence())
