import assert from 'node:assert/strict';
import { test } from 'node:test';
import { captureOrigin, engineSummary, publicCapture, validateOrigin } from '../scripts/capture/provenance.mjs';

const podman = engineSummary('podman', {
  version: { Version: '5.7.0' }, host: { hostname: 'private', security: { rootless: true } },
});
const docker = engineSummary('docker', { ServerVersion: '28.4.0', SecurityOptions: ['name=seccomp,profile=builtin'] });
const inputs = {
  sourceRepository: 'https://github.com/example/product', sourceSha: 'a'.repeat(40), sourceDirty: true,
  toolSha: 'b'.repeat(40), toolDirty: false, engine: podman,
};
const actions = { GITHUB_ACTIONS: 'true', GITHUB_SHA: inputs.sourceSha, GITHUB_REPOSITORY: 'example/product', GITHUB_RUN_ID: '123' };
const wsl = { WSL_DISTRO_NAME: 'Ubuntu' };

test('capture execution platform and container engine are independent', () => {
  for (const engine of [podman, docker]) {
    const origin = captureOrigin({ ...inputs, engine }, actions);
    assert.equal(origin.execution, 'github-actions');
    assert.equal(origin.workflowUrl, 'https://github.com/example/product/actions/runs/123');
    assert.deepEqual(origin.engine, engine);
  }
  assert.deepEqual(captureOrigin(inputs, wsl), { ...inputs, execution: 'local-wsl', workflowUrl: null });
  assert.throws(() => captureOrigin(inputs, {}), /WSL/);
  assert.throws(() => captureOrigin({ ...inputs, engine: docker }, wsl), /rootless/);
  assert.throws(() => captureOrigin({ ...inputs, engine: { ...podman, rootless: false } }, wsl), /rootless/);
  assert.throws(() => captureOrigin(inputs, { ...actions, GITHUB_SHA: 'c'.repeat(40) }), /checkout/);
  assert.throws(() => captureOrigin(inputs, { ...actions, HELLO_DOCKER_TOOL_SHA: 'c'.repeat(40) }), /checkout/);
  assert.throws(() => captureOrigin(inputs, { ...actions, GITHUB_REPOSITORY: 'other/product' }), /checkout/);
  assert.throws(() => engineSummary('podman', { version: { Version: '5.7.0' } }), /engine/);
  assert.throws(() => engineSummary('docker', { ServerVersion: '28.4.0' }), /engine/);
  assert.equal(engineSummary('docker', { ServerVersion: '28.4.0', SecurityOptions: ['name=rootless'] }).rootless, true);
});

test('publication requires exact revisions, explicit worktree status and matching workflow provenance', () => {
  const origin = captureOrigin(inputs, actions);
  for (const changed of [
    { execution: 'fixture' }, { execution: 'local-wsl' }, { sourceDirty: null }, { toolDirty: 0 },
    { sourceSha: 'abc' }, { toolSha: null }, { sourceRepository: 'https://github.com/other/repo' },
    { workflowUrl: origin.workflowUrl + '?altered' }, { workflowUrl: 'https://other.example/actions/runs/123' },
    { workflowUrl: null }, { engine: { ...podman, version: '' } },
  ]) assert.throws(() => validateOrigin({ ...origin, ...changed }));
});

test('public capture omits host-specific metadata and private diagnostics', () => {
  const hidden = 'private-machine-name';
  const view = publicCapture({
    ...captureOrigin(inputs, wsl), engine: { ...podman, host: hidden },
    errors: [hidden], artifacts: { hidden }, snapshots: { hidden },
    stages: [{ id: 'test', label: 'Test', imageId: 'a'.repeat(64), hidden }],
    base: { image: 'a'.repeat(64), hidden },
  });
  assert.deepEqual(view.engine, { name: 'podman', version: '5.7.0', rootless: true });
  assert.equal(view.sourceDirty, true);
  assert.ok(!JSON.stringify(view).includes(hidden));
});
