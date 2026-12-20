// Executed with mongosh inside a disposable Atlas Local replica set.
(async () => {
  const fs = require('node:fs');
  const assert = require('node:assert/strict');
  const { createHash } = require('node:crypto');
  const { rankByCosine } = require('/src/ranking.cjs');
  const read = name => fs.readFileSync('/src/' + name, 'utf8');
  const { expected, seed } = JSON.parse(read('instance.json'));
  assert.equal(db.getName(), 'sample_mflix');
  const path = 'plot_embedding_voyage_3_large';
  const filter = { [path]: { $type: 'binData' } };
  const counts = {
    movies: await db.movies.countDocuments({}),
    embedded: await db.embedded_movies.countDocuments({}),
    vectors: await db.embedded_movies.countDocuments(filter),
  };
  assert.deepEqual(counts, expected);

  await db.movies.createSearchIndex('movieSearchIndex', {
    mappings: { dynamic: false, fields: { plot: { type: 'string' }, directors: { type: 'string' } } },
  });
  const field = { type: 'vector', path, numDimensions: 2048, similarity: 'cosine' };
  const created = await db.runCommand({
    createSearchIndexes: 'embedded_movies',
    indexes: [{ type: 'vectorSearch', name: 'vector_index', definition: { fields: [field] } }],
  });
  assert.equal(created.ok, 1);
  async function ready(collection, name) {
    const until = Date.now() + 90000;
    while (Date.now() < until) {
      const [entry] = await collection.getSearchIndexes(name);
      if (entry?.queryable && entry.status === 'READY') return entry;
      if (entry?.status === 'FAILED') break;
      await sleep(1000);
    }
    throw new Error('Search index unavailable: ' + name);
  }
  const search = await ready(db.movies, 'movieSearchIndex');
  const vector = await ready(db.embedded_movies, 'vector_index');
  const actualField = vector.latestDefinition.fields[0];
  for (const [key, value] of Object.entries(field)) assert.equal(actualField[key], value);

  // Let mongosh evaluate the unmodified database expressions in their own scope.
  async function run(expression) {
    const tmp = fs.mkdtempSync('/tmp/mflix-official-');
    try {
      const body = expression.trim().replace(/;\s*$/, '');
      fs.writeFileSync(tmp + '/query.js', 'globalThis.__rows = (\n' + body + '\n);\n');
      await load(tmp + '/query.js');
      return await globalThis.__rows;
    } finally {
      delete globalThis.__rows;
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  }
  function facet(rows) {
    assert.equal(rows.length, 1);
    const [{ totalCount, results }] = rows;
    return {
      total: Number(totalCount[0]?.count ?? 0),
      movies: results.map(row => ({ id: row._id.toHexString(), title: row.title, year: Number(row.year) })),
    };
  }
  const textQuery = read('15-search-movies.js');
  const original = facet(await run(textQuery));
  const control = facet(await run(textQuery.replace("'love'", "'train'").replaceAll('Christopher Nolan', 'Edwin S. Porter')));

  const movie = await db.embedded_movies.findOne({ _id: ObjectId(seed.id) });
  assert.equal(movie.title, seed.title);
  assert.equal(Number(movie.year), seed.year);
  const binary = EJSON.serialize(movie[path]).$binary;
  assert.equal(binary.subType, '09');
  const packed = Buffer.from(binary.base64, 'base64');
  assert.equal(packed.length, 8194);
  assert.equal(packed[0], 0x27); // FLOAT32
  assert.equal(packed[1], 0);    // no padding
  const bytes = packed.subarray(2);
  const query = Array.from(movie[path].toFloat32Array());
  assert.equal(query.length, 2048);
  assert(query.every((n, i) => Number.isFinite(n) && n === bytes.readFloatLE(4 * i)));
  const sha256 = createHash('sha256').update(bytes).digest('hex');

  // Preserve case 16 exactly, including the possibility of a self-match.
  globalThis.queryVector = query;
  let neighbors;
  try {
    neighbors = await run(read('16-vector-search.js'));
  } finally {
    delete globalThis.queryVector;
  }
  // A movie may have multiple document IDs. Group after vector search, with
  // explicit tie-breaking before selecting one document per title and year.
  const exact = await db.embedded_movies.aggregate([
    { $vectorSearch: { index: vector.name, path, queryVector: query, exact: true, limit: 24 } },
    { $match: { _id: { $ne: movie._id } } },
    { $project: { title: 1, year: 1, score: { $meta: 'vectorSearchScore' } } },
    { $sort: { score: -1, _id: 1 } },
    { $group: { _id: { title: '$title', year: '$year' }, first: { $first: '$$ROOT' } } },
    { $replaceWith: '$first' },
    { $sort: { score: -1, _id: 1 } },
    { $limit: 5 },
  ]).toArray();

  // Recalculate every score without using either search result as an input.
  const documents = await db.embedded_movies.find(filter, { title: 1, year: 1, [path]: 1 }).toArray();
  const ranked = rankByCosine(documents, path, query);
  assert.equal(ranked.length, counts.vectors);
  const byId = new Map(ranked.map(row => [row.id, row]));
  const reference = ranked.filter(row => row.id !== seed.id && row.representative).slice(0, 5);
  assert.deepEqual(exact.map(row => row._id.toHexString()), reference.map(row => row.id));
  const enrich = rows => rows.map(row => {
    const item = byId.get(row._id.toHexString());
    assert(item);
    return { ...item, score: Number(row.score) };
  });
  print(JSON.stringify({
    counts,
    search: { index: search.name, original, control },
    vector: {
      index: vector.name, field: path, similarity: actualField.similarity, dimensions: query.length,
      seed: { ...seed, encoding: 'BSON subtype 9 / float32 LE', sha256 },
      checked: ranked.length, original: enrich(neighbors), recommendations: enrich(exact),
    },
  }));
})();
