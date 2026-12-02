# Performance

How to run:

```sh
swift build -c release --product Benchmark
.build/release/Benchmark
```

The benchmark (`Sources/Benchmark/main.swift`) builds three representative
workloads and validates each 50 times (10,000 validations per workload). It is
deterministic and fast; it is not part of the test suite.

Workloads:

- **flat-object** — a flat object with a few typed properties (`type`,
  `required`, `minLength`, `minimum`/`maximum`).
- **nested-ref** — an object whose `items` array uses a `$ref` into
  `definitions` (exercises reference resolution).
- **formats** — `format: email` and `format: ipv4` assertions with
  `validateFormats` on.

## Results

Release build, Apple silicon (M-series), macOS. Numbers are wall-clock
averages over 10,000 validations per workload; they vary by machine and
should be read as relative, not absolute.

| Workload     | ns/op  | notes                                  |
|--------------|--------|----------------------------------------|
| flat-object  | ~1,300 | scalar checks only                     |
| nested-ref   | ~8,600 | `$ref` resolution + nested applicators |
| formats      | ~2,200 | regex-based format assertions          |

Observations:

- Reference resolution and nested applicators dominate cost; a flat object is
  roughly an order of magnitude cheaper than a nested one with a `$ref`.
- Format assertions add measurable cost (regex matching) but stay in the same
  order of magnitude as plain validation.
- The flag output (`validate -> Bool`) short-circuits on the first failure;
  the basic/detailed outputs (`validateBasic`, `validateDetailed`) walk the
  whole schema and are slower by design, since they collect every error.

These figures are a baseline for v0.1.0. Re-run the benchmark after any
change that touches the hot path and record the delta here.
