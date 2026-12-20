const snapshots = import.meta.glob('../../../../evidence/*/result.json', { eager: true, import: 'default' })
export function evidenceFor(id: string): any {
  return snapshots[`../../../../evidence/${id}/result.json`]
}
export function hasEvidence(result: any): boolean {
  if (result?.status !== 'passed' || !/^[a-f0-9]{40}$/.test(result.source?.sha || '') ||
      !/^[a-f0-9]{40}$/.test(result.toolSha || '') || !result.engine?.version) return false
  if (result.execution === 'local-wsl') return result.engine.name === 'podman' && result.engine.rootless === true && result.workflowUrl === null
  return result.execution === 'github-actions' && ['podman', 'docker'].includes(result.engine.name) && Boolean(result.workflowUrl)
}
export function evidenceLabel(result: any): string {
  if (!result) return '待采集'
  if (!hasEvidence(result)) return '证据未通过'
  return (result.execution === 'local-wsl' ? 'WSL' : 'GitHub Actions') +
    (result.engine.name === 'podman' ? ' · Podman' : ' · Docker') + ' · 已通过'
}
