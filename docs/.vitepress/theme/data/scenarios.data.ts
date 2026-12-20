import { fileURLToPath } from 'node:url'
import { loadManifest } from '../../../../scripts/lib/manifest.mjs'
import { scenarioEvidence } from '../../../../scripts/lib/scenario-status.mjs'
import catalog from './catalog.json'

const root = fileURLToPath(new URL('../../../../', import.meta.url))
export interface ScenarioEvidence {
  status: 'pending' | 'verified' | 'stale' | 'invalid'
  reviewed?: boolean
  engine?: { name: string; version: string }
  execution?: string
  sourceSha?: string
  capturedAt?: string
}

export declare const data: Record<string, ScenarioEvidence>
export default {
  watch: ['../../../../evidence/*/*.*', '../../../../scenarios/*.json', '../../../../labs/**/*', '../../../../.env.versions'],
  load() {
    return Object.fromEntries(catalog.map(({ id }) => {
      const manifest = loadManifest(root, 'scenarios/' + id + '.json')
      return [id, scenarioEvidence(root, manifest)]
    }))
  },
}
