# ADR-0091 — Owner-local observations at M1 request and WAL boundaries

- **Status** Accepted for incremental implementation in serial M1.
- **Date** 2026-12-28
- **References** ADR-0011, ADR-0024, ADR-0035, ADR-0036, ADR-0080,
  REQ-OBS-001/002, REQ-WAL-006, REQ-AFF-004/008, INV-P6, INV-A11.

## Decision

Reuse the [bounded metrics partition](../implementazione/metriche-serie.md)
and the M1 owner's existing exclusion. One explicit configuration on a READY
handle creates one private window. The Serie UUID in byte order identifies
the Serie. The caller supplies the worker identity and a trusted monotonic
clock independent of the GET clock. The default uses internal real time and
its native ticks per second. Disabled handles retain no partition and take
no diagnostic clock samples. Close drops the partition and clock.

Measure one engine call from the READY check through cleanup, including
validation refusals and maintenance. Count absence and conflicts as successful
returns. A group counts once, including a mixed or all-conflict group. Its
actual applied population is visible separately at the WAL. One successful
data append counts the sealed group bytes. One completed strong flush records
the duration of the WAL call and the number of sealed records. Neither event
is an acknowledgment. Observe verified record-cache loads at the existing
counter boundary, including the miss on successful corruption fallback.
No maintenance I/O, queue, eviction or wire traffic is inferred.

Clock calls run under BUSY, including activation and capture. As with other
trusted adapters they must not block, reenter, cancel the owner or initiate
nonlocal transfers. An error, invalid tick or regression during observation
disables reporting for this window. Preserve the first diagnostic cause
separately, return no misleading snapshot and leave the engine outcome alone.
Counter saturation remains visible in valid snapshots. Only the owner may
capture at rest, including after a request has faulted the engine. A reset
takes effect only after copying the completed window at a strictly newer cut.

No new shared coordination, periodic task, I/O, wire field or persistent
format is required. Existing SEAL, durability and publication rules govern
all writes. This measures the serial engine, excluding Unix scheduling,
client latency, background activity and cross-worker publication.

## Verification

Exercise deterministic ticks, zero and saturated windows, exact group bytes
and applied counts, conflicts, cache fallback, owner isolation, callback
reentry, invalid clocks, request faults, reuse after reset and close. Compare
frontiers and reopened data. Measure warmed adapter allocation separately
from startup, snapshot copies and database work. Full qualification of
observability and the reference-platform latency targets remains open.
