// Run in mongosh on the ephemeral, offline Atlas Local instance.
(async () => {
  const fs = require('node:fs')
  const field = 'plot_embedding_voyage_3_large'
  const cursor = db.embedded_movies.find({ [field]: { $type: 'binData' } },
    { title: 1, year: 1, [field]: 1 }).sort({ _id: 1 })
  let count = 0
  const file = fs.openSync('/tmp/embeddings.ndjson', 'wx')
  try {
    while (await cursor.hasNext()) {
      const doc = await cursor.next()
      const binary = EJSON.serialize(doc[field]).$binary
      if (binary.subType !== '09') throw new Error('Not a binary vector')
      fs.writeSync(file, JSON.stringify({ id: doc._id.toHexString(), title: doc.title,
        year: Number(doc.year), data: binary.base64 }) + '\n')
      count++
    }
  } finally {
    fs.closeSync(file)
  }
  print(count)
})()
