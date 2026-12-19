// MongoDB execution lifecycle. Business rules are supplied by meta.rulesScript.
(async () => {
  const fs = require('node:fs');
  const path = require('node:path');
  const root = process.env.CASE_SERVICE_DIR;
  const { readMeta, hash, executionHashes } = require(path.join(root, 'scripts/meta.cjs'));
  const meta = readMeta(root);
  const filename = process.env.CASE_QUERY_FILE;
  const definition = meta.files.find(item => path.basename(item.input) === filename);
  if (!definition) throw new Error('Input is not declared in meta.json');
  const outputPath = path.join(root, definition.output);
  const recordPath = path.join(root, 'output/.verification', `${filename}.json`);
  const planPath = path.join(root, 'output/.verification', `${filename}.plan.json`);
  await load(path.join(root, meta.rulesScript));
  const rules = globalThis.CaseRules;
  if (!rules?.sourceDatabase || !rules.prepare || !rules.verify || !rules.snapshot) throw new Error('Invalid MongoDB rules script');
  const source = db.getSiblingDB(rules.sourceDatabase);
  let target = definition.database === 'temporary' ? source : source.getSiblingDB(definition.database);
  let temporaryDatabase = null;
  let temporaryDatabaseCreated = false;
  let result;
  let capturedPlan = null;
  let assertions = 0;
  const record = {
    schemaVersion: 3, runId: process.env.CASE_RUN_ID, id: definition.id, input: filename,
    status: 'running', startedAt: new Date().toISOString(),
    inputSha256: hash(path.join(root, definition.input)), ...executionHashes(root, meta),
    sourceDatabase: rules.sourceDatabase, preparationInputs: [],
  };
  if (record.runnerSha256 !== process.env.CASE_RUNNER_SHA256) throw new Error('Execution entry changed after startup');
  const saveRecord = () => fs.writeFileSync(recordPath, JSON.stringify(record, null, 2) + '\n');
  const check = (condition, message) => {
    if (!condition) throw new Error(message);
    assertions++;
  };
  // Capture the mongosh-transformed expression without changing input files.
  async function evalExpression(expression, globalKey) {
    const captureDir = fs.mkdtempSync('/tmp/mongo-case-query-');
    const captureFile = path.join(captureDir, 'expression.js');
    try {
      fs.writeFileSync(captureFile, `globalThis.${globalKey} = (\n${expression}\n);\n`);
      db = target;
      await load(captureFile);
      const value = await globalThis[globalKey];
      delete globalThis[globalKey];
      return value;
    } finally {
      if (fs.existsSync(captureFile)) fs.unlinkSync(captureFile);
      fs.rmdirSync(captureDir);
    }
  }
  async function execute(id, preparation = false) {
    const item = meta.files.find(candidate => candidate.id === id);
    if (!item) throw new Error(`Preparation input is not declared in meta.json: ${id}`);
    const input = path.join(root, item.input);
    const expression = fs.readFileSync(input, 'utf8').trim().replace(/;\s*$/, '');
    if (!/^(?:\s*\/\/[^\n]*\n)*\s*db\./.test(expression)) throw new Error('Input must be a database expression');
    if (preparation) record.preparationInputs.push({ input: path.basename(item.input), sha256: hash(input) });
    return evalExpression(expression, '__caseQueryResult');
  }
  function buildExplainExpression(rawExpression, operation) {
    const cleaned = rawExpression.trim().replace(/;\s*$/, '');
    if (operation === 'find') {
      const withoutToArray = cleaned.replace(/\.toArray\(\s*\)\s*$/, '');
      return `${withoutToArray}.explain('executionStats')`;
    }
    if (operation === 'findOne') {
      const match = cleaned.match(/^((?:\s*\/\/[^\n]*\n)*\s*db\.[A-Za-z0-9_]+)\.findOne\(([\s\S]*)\)$/);
      if (!match) throw new Error(`Cannot build explain expression for findOne: ${definition.id}`);
      return `${match[1]}.find(${match[2]}).limit(1).explain('executionStats')`;
    }
    if (operation === 'distinct') {
      const match = cleaned.match(/^((?:\s*\/\/[^\n]*\n)*\s*db\.[A-Za-z0-9_]+)\.distinct\(([\s\S]*)\)$/);
      if (!match) throw new Error(`Cannot build explain expression for distinct: ${definition.id}`);
      return `${match[1]}.explain('executionStats').distinct(${match[2]})`;
    }
    if (operation === 'aggregate') {
      const withoutToArray = cleaned.replace(/\.toArray\(\s*\)\s*$/, '');
      const match = withoutToArray.match(/^((?:\s*\/\/[^\n]*\n)*\s*db\.[A-Za-z0-9_]+)\.aggregate\(([\s\S]*)\)$/);
      if (!match) throw new Error(`Cannot build explain expression for aggregate: ${definition.id}`);
      return `${match[1]}.explain('executionStats').aggregate(${match[2]})`;
    }
    return null;
  }
  function collectPlanStages(node, stages = []) {
    if (!node || typeof node !== 'object') return stages;
    const targetNode = node.queryPlan || node;
    if (targetNode.inputStage) collectPlanStages(targetNode.inputStage, stages);
    if (Array.isArray(targetNode.inputStages)) {
      for (const child of targetNode.inputStages) collectPlanStages(child, stages);
    }
    if (targetNode.outerStage) collectPlanStages(targetNode.outerStage, stages);
    if (targetNode.innerStage) collectPlanStages(targetNode.innerStage, stages);
    if (Array.isArray(targetNode.shards)) {
      for (const shard of targetNode.shards) collectPlanStages(shard.winningPlan || shard.executionStages || shard, stages);
    }
    if (typeof targetNode.stage === 'string') {
      const label = targetNode.indexName ? `${targetNode.stage}(${targetNode.indexName})` : targetNode.stage;
      if (stages[stages.length - 1] !== label) stages.push(label);
    }
    return stages;
  }
  function summarizeExplain(rawExplain) {
    const normalized = JSON.parse(EJSON.stringify(rawExplain, null, 0, { relaxed: true }));
    let durationMs = 0;
    let keysExamined = 0;
    let docsExamined = 0;
    let nReturned = 0;
    let stages = [];
    if (normalized.executionStats) {
      durationMs = Number(normalized.executionStats.executionTimeMillis ?? 0);
      keysExamined = Number(normalized.executionStats.totalKeysExamined ?? 0);
      docsExamined = Number(normalized.executionStats.totalDocsExamined ?? 0);
      nReturned = Number(normalized.executionStats.nReturned ?? 0);
      stages = collectPlanStages(normalized.queryPlanner?.winningPlan || normalized.executionStats.executionStages);
    } else if (Array.isArray(normalized.stages) && normalized.stages.length > 0) {
      const cursorStage = normalized.stages[0]?.$cursor;
      const cursorStats = cursorStage?.executionStats;
      if (cursorStage) {
        stages = collectPlanStages(cursorStage.queryPlanner?.winningPlan || cursorStats?.executionStages);
      }
      const estimates = [Number(cursorStats?.executionTimeMillis ?? 0)];
      keysExamined = Number(cursorStats?.totalKeysExamined ?? 0);
      docsExamined = Number(cursorStats?.totalDocsExamined ?? 0);
      for (const stage of normalized.stages) {
        if (typeof stage.executionTimeMillisEstimate === 'number') estimates.push(stage.executionTimeMillisEstimate);
        if (!stage.$cursor) {
          const operator = Object.keys(stage).find(key => key.startsWith('$'));
          if (operator) stages.push(operator);
          if (typeof stage.totalKeysExamined === 'number') keysExamined += stage.totalKeysExamined;
          if (typeof stage.totalDocsExamined === 'number') docsExamined += stage.totalDocsExamined;
        }
      }
      durationMs = Math.max(...estimates);
      const lastStage = normalized.stages[normalized.stages.length - 1];
      nReturned = typeof lastStage?.nReturned === 'number' ? lastStage.nReturned : Number(cursorStats?.nReturned ?? 0);
    } else {
      throw new Error(`Unexpected MongoDB explain shape for ${definition.id}`);
    }
    const stageText = stages.length ? stages.join(' → ') : 'PLAN';
    const plan = {};
    for (const key of ['explainVersion', 'queryPlanner', 'executionStats', 'stages', 'command', 'ok']) {
      if (Object.hasOwn(normalized, key)) plan[key] = normalized[key];
    }
    return {
      execution: {
        durationMs,
        summary: `${stageText} · 扫描 ${keysExamined.toLocaleString('en-US')} 键 / ${docsExamined.toLocaleString('en-US')} 文档`,
        metrics: [
          { label: '扫描索引键', value: keysExamined, unit: 'keys' },
          { label: '扫描文档', value: docsExamined, unit: 'docs' },
          { label: '返回记录', value: nReturned, unit: 'docs' },
        ],
      },
      plan,
    };
  }
  try {
    record.mongoDBVersion = await source.version();
    record.mongoshVersion = version();
    record.sourceSnapshot = await rules.snapshot(source);
    saveRecord();
    const reason = rules.skipReason?.(definition);
    if (reason) {
      record.status = 'skipped';
      record.reason = reason;
    } else {
      if (definition.database === 'temporary') {
        temporaryDatabase = `hello_case_validation_${new ObjectId().toHexString()}`;
        check(!(await source.getMongo().getDBNames()).includes(temporaryDatabase), 'Temporary database already exists');
        target = source.getSiblingDB(temporaryDatabase);
        temporaryDatabaseCreated = true;
        record.writeDatabase = temporaryDatabase;
        record.temporaryDatabaseCreated = true;
        saveRecord();
        await rules.createTemporaryDatabase(target);
      }
      const context = { definition, source, target, check, record, execute, root, hash };
      rules.bindParameters?.(context);
      await rules.prepare(context);
      result = await execute(definition.id);
      await rules.verify(context, result);
      check(result !== undefined, 'Database expression returned undefined');
      const explainExpr = buildExplainExpression(fs.readFileSync(path.join(root, definition.input), 'utf8'), definition.operation);
      if (explainExpr) {
        const rawExplain = await evalExpression(explainExpr, '__casePlanResult');
        check(rawExplain && Number(rawExplain.ok) === 1, 'Explain executionStats did not succeed');
        const summarized = summarizeExplain(rawExplain);
        record.execution = summarized.execution;
        capturedPlan = summarized.plan;
      }
      record.status = 'passed';
    }
  } catch (error) {
    record.status = 'failed';
    record.error = { name: error.name, message: error.message };
  } finally {
    if (temporaryDatabaseCreated) {
      try {
        check(/^hello_case_validation_[0-9a-f]{24}$/.test(temporaryDatabase), 'Cleanup namespace rejected');
        check((await target.dropDatabase()).ok === 1, 'Temporary database cleanup failed');
        record.cleanup = 'temporary validation database removed';
      } catch (error) {
        record.status = 'failed';
        record.cleanupError = { name: error.name, message: error.message };
      }
    }
    record.assertions = assertions;
    record.finishedAt = new Date().toISOString();
    if (record.status === 'passed') {
      const serialized = EJSON.stringify(result, null, 2, { relaxed: true }) + '\n';
      JSON.parse(serialized);
      fs.writeFileSync(`${outputPath}.part`, serialized);
      fs.renameSync(`${outputPath}.part`, outputPath);
      record.output = path.basename(definition.output);
      record.outputSha256 = hash(outputPath);
      if (capturedPlan) {
        const planSerialized = JSON.stringify(capturedPlan, null, 2) + '\n';
        JSON.parse(planSerialized);
        fs.writeFileSync(`${planPath}.part`, planSerialized);
        fs.renameSync(`${planPath}.part`, planPath);
        record.planOutput = `.verification/${filename}.plan.json`;
        record.planSha256 = hash(planPath);
      }
    }
    saveRecord();
    print(JSON.stringify({ input: filename, status: record.status, output: record.output || null, plan: record.planOutput || null, error: record.error?.message || record.cleanupError?.message || null }));
  }
  if (record.status === 'failed') quit(1);
})();
