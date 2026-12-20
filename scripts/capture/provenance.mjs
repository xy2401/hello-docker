// Pure validation shared by the staged collector and the other evidence readers.
const repositoryUrl = /^https:\/\/github\.com\/[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/;
const commit = /^[a-f0-9]{40}$/;
const version = /^v?\d+(?:\.\d+){1,3}(?:[-+.][\w.+-]+)?$/;

function checkEngine(engine) {
  if (!engine || !['podman', 'docker'].includes(engine.name) || typeof engine.version !== 'string' ||
      !version.test(engine.version) || typeof engine.rootless !== 'boolean') {
    throw new Error('Invalid container engine metadata');
  }
}

export function engineSummary(name, info) {
  const engine = name === 'podman'
    ? { name, version: info?.version?.Version, rootless: info?.host?.security?.rootless }
    : { name, version: info?.ServerVersion, rootless: Array.isArray(info?.SecurityOptions)
      ? info.SecurityOptions.some(option => /(?:^|,)name=rootless(?:,|$)/.test(option)) : undefined };
  checkEngine(engine);
  return engine;
}

export function validateOrigin({ execution, engine, sourceRepository, sourceSha, sourceDirty, toolSha, toolDirty, workflowUrl }) {
  checkEngine(engine);
  if (typeof sourceRepository !== 'string' || !repositoryUrl.test(sourceRepository) ||
      ![sourceSha, toolSha].every(value => typeof value === 'string' && commit.test(value)) ||
      typeof sourceDirty !== 'boolean' || typeof toolDirty !== 'boolean') {
    throw new Error('Missing repository, product/tool revision or worktree state');
  }
  if (execution === 'local-wsl') {
    if (engine.name !== 'podman' || !engine.rootless || workflowUrl !== null) {
      throw new Error('WSL capture requires rootless Podman and no workflow URL');
    }
  } else if (execution === 'github-actions') {
    const base = sourceRepository + '/actions/runs/';
    if (typeof workflowUrl !== 'string' || !workflowUrl.startsWith(base) || !/^[1-9][0-9]*$/.test(workflowUrl.slice(base.length))) {
      throw new Error('Missing or unrelated GitHub Actions workflow URL');
    }
  } else {
    throw new Error('Unsupported capture origin');
  }
}

export function captureOrigin(source, env) {
  const onActions = env.GITHUB_ACTIONS === 'true';
  if (onActions) {
    if (env.GITHUB_SHA !== source.sourceSha || source.sourceRepository !== 'https://github.com/' + env.GITHUB_REPOSITORY) {
      throw new Error('Actions product checkout does not match the workflow source');
    }
  } else if (!env.WSL_DISTRO_NAME?.trim()) {
    throw new Error('Capture requires GitHub Actions or WSL');
  }
  if (env.HELLO_DOCKER_TOOL_SHA && env.HELLO_DOCKER_TOOL_SHA !== source.toolSha) {
    throw new Error('Tool checkout does not match the selected revision');
  }
  const origin = {
    ...source,
    execution: onActions ? 'github-actions' : 'local-wsl',
    workflowUrl: onActions ? source.sourceRepository + '/actions/runs/' + env.GITHUB_RUN_ID : null,
  };
  validateOrigin(origin);
  return origin;
}

// Raw engine info, host paths, scan diagnostics and private artifacts stay in
// the archive. Every public file is covered by the outer manifest's hashes.
export function publicCapture(state) {
  validateOrigin(state);
  const { id, protocolVersion, status, execution, platform, sourceRepository, sourceSha, sourceDirty,
    toolSha, toolDirty, sourceHashes, recipeSha256, capturedAt, workflowUrl } = state;
  const { name, version, rootless } = state.engine;
  const { image, source, indexDigest } = state.base;
  const stages = state.stages.map(({ id, label, imageId, parentImageId }) => ({ id, label, imageId, parentImageId }));
  return {
    id, protocolVersion, status, execution, engine: { name, version, rootless }, platform,
    sourceRepository, sourceSha, sourceDirty, toolSha, toolDirty, sourceHashes, recipeSha256, capturedAt, workflowUrl,
    base: { image, ...(source && { source }), ...(indexDigest && { indexDigest }) }, stages,
  };
}
