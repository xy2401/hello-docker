"""Shared, offline driver. Only input vectors and query positions enter the container."""
from collections import namedtuple
import json
from pathlib import Path
import struct
import time
import urllib.error
import urllib.request

Movie = namedtuple("Movie", "row film year vector")


def movies():
    record = struct.Struct("<II2048f")
    data = Path("/dataset/movies.f32").read_bytes()
    return [Movie(i, key, year, coords) for i, (key, year, *coords)
            in enumerate(record.iter_unpack(data))]


def batches(rows, size=64):
    for start in range(0, len(rows), size):
        yield rows[start:start + size]


def request(method, url, body=None, headers=None, timeout=35):
    if body is not None and not isinstance(body, bytes):
        body = json.dumps(body, allow_nan=False, separators=(",", ":")).encode()
    headers = {"Content-Type": "application/json", **(headers or {})}
    req = urllib.request.Request(url, data=body, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            return json.load(response)
    except urllib.error.HTTPError as exc:
        raise RuntimeError(exc.read(600).decode(errors="replace")) from exc


def top5(hits, query, minimum):
    best = {}
    for key, year, score in hits:
        if key == query.film or year < minimum:
            raise ValueError("Server did not apply the requested filter")
        best[key] = max(best.get(key, -1), score)
    return sorted(best.items(), key=lambda pair: (-pair[1], pair[0]))[:5]


def measure(rows, count, searches, **details):
    """One untimed warm-up then five sequential client round trips per case."""
    spec = json.loads(Path("/src/instance.json").read_text())
    result = {"documents": count, "films": len({row.film for row in rows}),
              "details": details, "modes": {}}
    for label, search in searches.items():
        samples = []
        for index in spec["queryRows"]:
            query = rows[index]
            for minimum in (0, 2000):
                samples.append((query, minimum, {
                    "row": index, "minYear": minimum,
                    "top": top5(search(query, minimum), query, minimum), "ms": []
                }))
        # Interleave the four queries instead of repeatedly issuing one request.
        for _ in range(5):
            for query, minimum, sample in samples:
                start = time.perf_counter_ns()
                hits = list(search(query, minimum))
                elapsed = time.perf_counter_ns() - start
                top = top5(hits, query, minimum)
                if [key for key, _ in top] != [key for key, _ in sample["top"]]:
                    raise ValueError(f"Ranking changed during measurement: {label} {query.row}")
                sample["ms"].append(round(elapsed / 1e6, 4))
        result["modes"][label] = [item for _, _, item in samples]
    print(json.dumps(result, allow_nan=False, separators=(",", ":")))
