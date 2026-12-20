import fs from 'node:fs'
import path from 'node:path'
import { checkEvidence } from './evidence.mjs'
import { validateReview } from './review-podman.mjs'
import { within } from './paths.mjs'

// A new run takes precedence. If it fails validation, expose the failure
// instead of presenting an older successful review as the current result.
export function scenarioEvidence(root, manifest) {
  const id = manifest.id
  try {
    const directory = within(root, manifest.output.evidenceDir)
    const hasRun = fs.existsSync(path.join(directory, 'result.json'))
    const reviewFile = within(root, manifest.output.evidenceDir + '/review.json')
    if (!hasRun && !fs.existsSync(reviewFile)) return { id, status: 'pending' }
    const record = hasRun ? checkEvidence(root, manifest, directory)
      : validateReview(JSON.parse(fs.readFileSync(reviewFile, 'utf8')), root, manifest.manifestPath)
    const { engine, capturedAt, execution, workflowUrl, sourceDirty, toolDirty, toolSha, runId } = record
    return { id, status: 'verified', reviewed: !hasRun, capturedAt, execution, workflowUrl, engine,
      sourceSha: hasRun ? record.source.sha : record.sourceSha, sourceDirty, toolSha, toolDirty, runId,
      assertions: record.assertions, images: record.images, builtImage: record.builtImage, platform: record.platform,
      exitCode: record.exitCode, timeMs: record.timeMs }
  } catch (error) {
    return { id, status: /Evidence is stale|Source changed:|Source set changed/.test(error.message) ? 'stale' : 'invalid' }
  }
}
