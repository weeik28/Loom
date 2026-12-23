# GPUI in Loom on Apple M4

Compared [parent 62d65d5c](https://github.com/weeik28/Loom/commit/62d65d5cec063067e3388038e257c941195d0890) and [gpui-update d7c97fa3](https://github.com/weeik28/Loom/commit/d7c97fa3648a41cc36eb329276bd806a65d5a1b1). Only the GPUI revisions and lockfiles differ. [GPUI changes](https://github.com/TelegramMessenger/gpui/compare/27502139ee8f0ed84aa83819627534955d10ee53...21dbea9e6d805969700f9cf62b4595d7b9be5f61).

Across both orders, the media grid used 3.84–4.22% less peak memory and 4.46–4.60% less settled memory. The chat list required 2.29–2.82% more instructions per frame. Its increase in idle submissions did not repeat. All 32 pairs of day and night images matched byte for byte.

Both sides used the same optimized LoomLayoutBench compiled at the parent and selected their own signed renderer with LOOM_GPUI_BUNDLE. The Arena JSON commit therefore identifies the benchmark parent for both sides. Bundle hashes and GPUI revisions are in [comparison.json](comparison.json).

MacBook Air M4, 16 GB, macOS 27.2.1. Swift 6.4.2 with native SwiftPM, Rust 1.100.0 with runtime_shaders. Five paced active runs and five settled runs per scenario and version. Alternating order by scenario, starting with the parent. Medians below. Positive saving means less process memory. Two scenarios were rerun in reverse order below. The reference machine determines records.

| Scenario | Peak before (MiB) | After | Saved | Settled before (MiB) | After | Saved | Frame p95 before → after (ms) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| chatlist-hover-sweep | 146.22 | 144.38 | +1.3% | 146.20 | 144.40 | +1.2% | 3.493 → 3.119 |
| sticker-grid-fling | 222.81 | 225.06 | -1.0% | 225.20 | 226.00 | -0.4% | 3.634 → 3.414 |
| chat-fling-live | 312.35 | 315.53 | -1.0% | 306.60 | 308.50 | -0.6% | 4.195 → 4.028 |
| media-grid-fling | 392.77 | 377.70 | +3.8% | 396.80 | 379.10 | +4.5% | 3.877 → 3.613 |

## Checks in reverse order

The first pass flagged lower memory on media-grid-fling and higher instruction and idle submission counts on chatlist-hover-sweep. I repeated those two comparisons in the opposite order with five new active and five new settled runs per version. For each metric the first and second columns below compare the same revisions. The last column gives the two local compare_track classifications.

| Scenario | Metric | First pass | Reverse order | Local verdicts |
| --- | --- | ---: | ---: | --- |
| media-grid-fling | Peak MiB | 392.767 → 377.704 (+3.84%) | 391.657 → 375.142 (+4.22%) | win / win |
| media-grid-fling | Settled MiB | 396.800 → 379.100 (+4.46%) | 388.800 → 370.900 (+4.60%) | win / win |
| media-grid-fling | Mirror p99 ms | 1.109 → 0.957 | 0.837 → 0.769 | win / same |
| chatlist-hover-sweep | Peak MiB | 146.220 → 144.376 (+1.26%) | 145.892 → 144.095 (+1.23%) | same / same |
| chatlist-hover-sweep | Settled MiB | 146.200 → 144.400 (+1.23%) | 146.100 → 144.300 (+1.23%) | same / same |
| chatlist-hover-sweep | M instructions/frame | 4.888 → 5.026 | 4.896 → 5.008 | worse / worse |
| chatlist-hover-sweep | Idle submissions/frame | 0.083 → 0.117 | 0.117 → 0.117 | worse / same |

Peak and settled values are medians of process footprints. The settled run takes the peak over 600 frames after activity. The frame p95 in the first table is the median of five per-run p95 values. Idle submissions and mirror p99 each have one aggregate per side per pass. Frame time did not clear the comparison threshold on any of the four initial pairs.

This is a local comparison of a dependency update spanning multiple GPUI commits. It cannot establish a record, a reward or which renderer change caused a difference. The initial run flags a regression in chat list instructions and idle submissions, which rules out treating the full set as an Arena win.

## Render checks

32 day and night PNGs compared in separate unpaced runs. All 32 pairs have identical SHA-256 hashes. [Hashes](png-check.json).

## Raw results

- chatlist-hover-sweep · [parent](runs/chatlist-hover-sweep-base.json) · [update](runs/chatlist-hover-sweep-new.json)
- sticker-grid-fling · [parent](runs/sticker-grid-fling-base.json) · [update](runs/sticker-grid-fling-new.json)
- chat-fling-live · [parent](runs/chat-fling-live-base.json) · [update](runs/chat-fling-live-new.json)
- media-grid-fling · [parent](runs/media-grid-fling-base.json) · [update](runs/media-grid-fling-new.json)
- media-grid-fling reversed · [parent](repeat/media-grid-fling-base.json) · [update](repeat/media-grid-fling-new.json)
- chatlist-hover-sweep reversed · [parent](repeat/chatlist-hover-sweep-base.json) · [update](repeat/chatlist-hover-sweep-new.json)
