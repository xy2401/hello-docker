# 向量数据与检索验证

为什么用 19 份程序和不同数据库查同一部电影，能逐项核对结果？它们读取相同的坐标，采用相同的电影键和排序规则。采集器在容器外保留答案，先验证输入，再根据真实返回值判断结果。

## 数据来源

[MongoDB 官方 sample_mflix 样本](https://www.mongodb.com/docs/manual/sample-data/sample-mflix/)的 `embedded_movies` 集合含电影情节向量。这里使用 `plot_embedding_voyage_3_large` 中已有的二进制坐标，无需付费 API、模型权重或 API 密钥。

| 项目 | 本批次 |
| --- | --- |
| 输入归档 | `sampledata.archive`，398,249,219 字节 |
| 原始集合 | 3,483 条文档，其中 3,403 条有符合格式的向量 |
| 向量 | BSON 子类型 9，2,048 维 float32，按小端序读取 |
| 电影键 | 按片名和年份归为 3,278 组，10 个年份范围取起始年 |
| 运行来源 | WSL，Rootless Podman，临时 MongoDB Atlas Local 实例 |
| 派生文件 | `movies.f32`，27,904,600 字节 |
| 文件 SHA-256 | `8b26d74c1a60033e55f9b94d73879f9f21798d8ac77fc56f3903c88acf5d5b5e` |

每行 8,200 字节。偏移 0 和 4 是 uint32 电影键与年份，偏移 8 开始为连续坐标。先将指定的《黑客帝国》记录移到第 0 行，其余按文档 ID 排序。相同片名与年份可能有多条记录，使用按首次出现顺序分配的同一电影键。这个分组方式也可能合并同年同名的不同作品。

## 用现有数据复现

在 WSL 的 Hello Docker 仓库根目录，先准备锁定的 Atlas Local 镜像与官方归档。默认读取 `~/.cache/hello-docker/mongodb/sampledata.archive`。下列命令只使用已有文件和镜像。

```sh
node scripts/vectors/prepare.mjs
```

已有归档在其他位置时，传入 `--archive /path/to/sampledata.archive`。只有明确给出 `--download` 才会请求官方归档，且目标必须不存在。默认流程不下载数据，容器一律禁止拉取镜像。

1. 核对归档的大小、摘要和种子向量。启动内网中的一次性服务，只恢复 `sample_mflix.embedded_movies`。
2. 导出符合条件的行，保留原始 float32 位模式。在 `~/.cache/hello-docker/vectors/` 下写入 `movies.f32`，已有文件必须与新结果同摘要。
3. 对四部电影分别扫描全库和 2000 年起的电影。将第一组前五名与原始 MongoDB 样本实测再次比对。首次写入 `demos/vectors/movie-reference.json`，重复运行核对内容并保留原记录。
4. 每次采集重新检查数据文件长度与 SHA-256。程序只读挂载 `/dataset` 和声明的源码。SQL 导入需要文本时，临时生成以竖线分隔的表，坐标保留九位有效数字以便回读为同一 float32。

大文件不进入 Git，也不随文档页面分发。可将 `HELLO_DATASET_DIR` 指向已经备好的向量文件目录。产品仓库独立保存小型参考文件和校验器，文档构建不需要兄弟仓库、容器或样本归档。

## 先验证正确性

查询电影是 The Matrix、The Great Train Robbery、The Dark Knight 与 Inception。先排除相同电影键，并按要求应用年份条件，再用 `(1 + cosine) / 2` 将相似度转成 0 到 1 的分数。每部电影保留最高分，按分数降序排列，同分按电影键升序。

| 验证范围 | 判定方式 |
| --- | --- |
| 语言程序 | 核对文档数、电影数及 The Matrix 全库前五名的键和分数 |
| 数据库精确查询 | 对四部电影分别核对两个范围下的前五名，逐项分数容差为 0.00001 |
| 近似检索 | 用独立全量扫描作基准，按电影键计算 Recall@5，重复键不能增加命中数 |
| 客户端计时 | 每种模式与范围包含四个查询，每个预热一次再交错采样五次，保留 20 个原始耗时 |

召回率只看前五名中相同电影的比例。排名顺序和分数仍要另行核对。P50 和 P95 取排序后第 10、19 个样本。不同客户端的序列化、网络和驱动开销各异，全流程启动时间也不能当作查询延迟。

## 交给产品仓库复测

把 `HELLO_DOCKER_HOME` 设置成 Hello Docker 检出目录的绝对路径。进入对应仓库根目录，按需单独运行。实际采集需使用干净的源码版本和已缓存的镜像。

- [Hello Lang](https://github.com/xy2401/hello-lang/blob/main/docs/matrix/vector-movies.md) 保存语言程序、版本命令、标准输出与精度对照。
- [Hello SQL](https://github.com/xy2401/hello-sql/blob/main/docs/matrix/vector-benchmark.md) 保存各数据库的建表、导入、查询与实测记录。

```sh
# 在 Hello Lang 中
npm run collect:examples -- --dataset movies.f32 --plan
npm run collect:examples -- --engine podman --example demos/python/vectors/movies.py

# 在 Hello SQL 中
npm run collect:vectors -- qdrant milvus mongodb
```

容器进程失败、源文件变化、数据摘要不匹配、返回重复电影或查询条件缺失都会让校验失败。原始采集结果包含平台、引擎、工作区状态、镜像摘要、源码提交和工具提交，可从各站的结果页追溯。
