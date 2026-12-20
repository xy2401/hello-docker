// Run only in the disposable Atlas Local instance prepared by collect.mjs.
(async () => {
  const fs = require('node:fs');
  const assert = require('node:assert/strict');
  const read = file => fs.readFileSync('/src/' + file, 'utf8');
  const movies = EJSON.parse(read('17-vector-hydration.js.json'));
  assert.equal(db.getName(), 'sample_mflix');
  assert.equal(await db.movies.countDocuments(), 0);
  assert.equal(movies.length, 3);
  await db.movies.insertMany(movies);
  await db.movies.createSearchIndex('movieSearchIndex', {
    mappings: { dynamic: false, fields: { plot: { type: 'string' }, directors: { type: 'string' } } },
  });

  // Check index availability independently. Never synthesize a Voyage embedding.
  await db.createCollection('embedded_movies');
  const vector = {
    type: 'vector', path: 'plot_embedding_voyage_3_large', numDimensions: 2048, similarity: 'cosine',
  };
  const created = await db.runCommand({
    createSearchIndexes: 'embedded_movies',
    indexes: [{ type: 'vectorSearch', name: 'vector_index', definition: { fields: [vector] } }],
  });
  assert.equal(created.ok, 1);

  const ready = async (collection, name) => {
    const until = Date.now() + 60000;
    while (Date.now() < until) {
      const entries = await collection.getSearchIndexes(name);
      if (entries[0]?.queryable && entries[0].status === 'READY') return entries[0];
      if (entries[0]?.status === 'FAILED') break;
      await sleep(750);
    }
    throw new Error('Search index unavailable: ' + name);
  };
  const searchIndex = await ready(db.movies, 'movieSearchIndex');
  const vectorIndex = await ready(db.embedded_movies, 'vector_index');
  const [indexed] = await db.movies.aggregate([
    { $search: { index: searchIndex.name, exists: { path: 'plot' } } }, { $count: 'count' },
  ]).toArray();
  assert.equal(Number(indexed.count), movies.length);

  // As in run-query.js, let mongosh transform the original database expression.
  async function run(expression) {
    const tmp = fs.mkdtempSync('/tmp/mflix-expression-');
    try {
      fs.writeFileSync(tmp + '/search.js', 'globalThis.__facet = (\n' + expression + '\n);\n');
      await load(tmp + '/search.js');
      return await globalThis.__facet;
    } finally {
      delete globalThis.__facet;
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  }
  const original = read('15-search-movies.js').trim().replace(/;\s*$/, '');
  const actual = await run(original);
  const control = await run(original.replace("'love'", "'train'").replaceAll('Christopher Nolan', 'Edwin S. Porter'));
  print(JSON.stringify({
    sample: '17-vector-hydration', indexed: Number(indexed.count), searchIndex: searchIndex.name,
    original: actual,
    control: control.map(({ totalCount, results }) => ({
      totalCount, results: results.map(row => ({ id: row._id.toHexString(), title: row.title })),
    })),
    vectorIndex: {
      name: vectorIndex.name, queryable: vectorIndex.queryable,
      dimensions: vectorIndex.latestDefinition.fields[0].numDimensions,
      documents: await db.embedded_movies.countDocuments(),
    },
  }));
})();
