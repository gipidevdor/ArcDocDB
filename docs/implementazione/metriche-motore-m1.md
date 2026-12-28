# Measuring M1 requests, cache loads and WAL groups

[ADR-0091](../adr/0091-engine-metrics.md) connects the
[metrics partition](metriche-serie.md) to a serial M1 engine. One READY owner
can measure a workload without exposing a mutable counter or changing the
client protocol. Handles start with measurement disabled.

## Take a window

With an open `engine`, run this on its owning thread. The example uses the
standard internal real-time clock and reports the P99 interval in native ticks.

```lisp
(arcdocdb.engine:configura-metriche-motore engine)
;; Issue data requests on this handle.
(multiple-value-bind (image status cause)
    (arcdocdb.engine:istantanea-metriche-motore engine)
  (ecase status
    (:ok
     (let ((latency (arcdocdb.metrics:istantanea-metriche-latenza-richieste image)))
       (values (multiple-value-list (arcdocdb.metrics:tasso-contatore image :richieste))
               (multiple-value-list (arcdocdb.metrics:percentile-latenza latency 990))
               (arcdocdb.metrics:metriche-complete-p image))))
    (:disabled nil)
    (:faulted (error cause))))
```

The rate tuple contains requests per second, status and completeness. With
no elapsed time the rate is unavailable. The percentile tuple contains the
inclusive lower and upper bounds, range status and completeness. Use 500,
950, 990 and 999 for P50, P95, P99 and P99.9. Empty populations return
`:empty`. Retain the range and completeness flags when reporting results.

Call capture with `:reset t` to copy the old window and start the next at
the same tick. The cut must be strictly later than the previous start. If the
clock has yet to advance, capture without reset or defer the reset. The owner
may capture after an engine fault, before close. A capture allocates independent
arrays. Bound the number of images retained by the application.

## Configuration and failure handling

- `:worker` defaults to 0. Choose a stable ID for the owner when aggregating.
  The Serie identity is the 16 UUID bytes interpreted most significant first.
  Combine only disjoint partitions with the same window and clock domain.
- `:clock` defaults to `get-internal-real-time`. The default `:configuration`
  uses `:tick`, `internal-time-units-per-second` and a 60-second regular range.
  The default clock rejects a custom configuration with a different tick
  scale. A custom clock must match the configured units, scale and domain. Its integer
  ticks must be nondecreasing and fit 0 through 2^60−1. Use a separate, trusted,
  nonblocking clock that neither reenters the engine nor transfers control.
- Passing `:clock nil` disables the window. Reconfiguration replaces the old
  window only after successful validation and construction. Close releases
  the clock and partition. No measurement survives reopening.
- Clock or recording errors stop observation for that window. Capture returns
  `nil`, `:faulted` and the first diagnostic cause. A new configuration on a
  READY engine starts fresh. This diagnostic status is independent of the
  engine state. Normal saturation preserves the accepted prefix and marks the
  affected counters incomplete. Other event families continue.

## Event boundaries

| Boundary | What the image includes |
|---|---|
| Data API after owner and READY checks | One request through cleanup, including preflight and any required maintenance. Invalid owners and reentry never sample the clock. |
| GET and versioned GET | One request per lookup. Absence and conflicts are successful results. An error or incomplete exit counts as an error. |
| PUT, DELETE and conditional writes | One request per call. A conflict skips append and flush. |
| Ordinary, conditional or mixed write group | One request for the entire call. Only applied members contribute to WAL records. An all-conflict group contributes none. |
| WAL append | One completed logical data group, including every SEAL byte, independent of how many underlying writes were needed. |
| WAL flush | Duration of the successful strong WAL call and its record count. Publication may still fail. A flush count alone cannot establish an acknowledgment. |
| Verified record cache | One hit or miss per completed lookup. Successful fallback after failed verification adds both a miss and a verification error. Missing keys and disabled cache add neither. |

The window excludes startup, CLI and Unix queue time, socket transfers, client
latency, index page cache, cache eviction and maintenance WAL traffic. Queue
depths remain unobserved. The standalone per-handle cache totals continue
across metric resets. Scheduler, GC and multiworker publication remain open.

## Verification

The [engine tests](../../tests/engine/metrics.lisp) use deterministic ticks,
actual append offsets and recovered values across v1/v2 and legacy, resident
and paged primary storage. They check exact event counts, multiple return
values, mixed and rejected operations, immutable images, cache corruption,
rotation, clock faults at each request and flush boundary, failed resets,
thread ownership, reentry and nonlocal request exits. A combined failure
checks that a clock error cannot replace the original write error. A rejected
counter update must still allow the strong commit to complete.

The allocation fixture first measures 100,000 warmed adapter iterations with
clock and event updates, excluding database work. The next two windows each
measure 150,000 calls across cached versioned GET, absent GET and conflicting
conditional DELETE with observation disabled and enabled. All spans exclude
construction, warmup, capture and reporting. The whole-process allocation
counter remains active in normal verification. Coverage instrumentation changes
allocation, so its [separate run](ci-statistiche.md) requires ordinary proof.
Run `make check` for repository verification. These cases do not qualify
production throughput, complete C1 coverage or the phase exit criteria.
