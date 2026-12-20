import { data, type ScenarioEvidence } from './scenarios.data'

export function evidenceFor(id: string): ScenarioEvidence {
  return data[id]
}
export function hasEvidence(result: ScenarioEvidence): boolean {
  return result?.status === 'verified'
}
export function evidenceLabel(result: ScenarioEvidence): string {
  if (!result || result.status === 'pending') return '待采集'
  if (result.status === 'stale') return '源码已变更，待复核'
  if (!hasEvidence(result)) return '证据未通过'
  const place = result.execution === 'local-wsl' ? 'WSL' : 'GitHub Actions'
  const engine = result.engine?.name === 'podman' ? 'Podman' : 'Docker'
  return [place, engine, result.reviewed ? '历史实测已复核' : '已通过'].join(' · ')
}
