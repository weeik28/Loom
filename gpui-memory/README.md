# GPUI and Core Animation on MacBook Air M4

Local baseline on [Loom d839511f](https://github.com/TelegramMessenger/Loom/commit/d839511f012b5d2a3c6cd880ad826197fe615369), GPUI pinned to 27502139. MacBook Air (Mac16,13), Apple M4, 16 GB, macOS 27.2.1 (26B131), arm64. Swift 6.4.2 and Rust 1.100.0. No changes to the checkout's sources, scenario definitions or Arena code.

## Process snapshots

One fresh parent and one layout child per row, in the order below. Each child ran the standard 25-second loop. The two tools sampled the same verified child. The binary mapped LoomGPUI in all four GPUI runs and in none of the CA runs. Each pair of text files shares a run label.

Figures in MiB. Current and peak come from the auxiliary phys_footprint and phys_footprint_peak lines of footprint -v, rounded by macOS. These peaks span a repeating loop. Graphics, IOSurface, accelerator, raster and small malloc are selected dirty pages at the sampling instant. They cannot be summed to recover the peak or used as a prediction of savings.

| Scene | Backend | Current | Peak | Graphics | IOSurface | Accelerator | Raster | Small malloc |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| chatlist-hover-sweep | GPUI | 146.0 | 164.0 | 52.9 | 30.3 | 8.5 | 24.0 | 20.0 |
| chatlist-hover-sweep | CA | 55.0 | 57.0 | 0.0 | 0.0 | 0.0 | 28.2 | 19.1 |
| sticker-grid-fling | GPUI | 226.0 | 237.0 | 48.9 | 33.1 | 25.0 | 68.8 | 39.4 |
| sticker-grid-fling | CA | 42.0 | 44.0 | 0.0 | 0.0 | 0.0 | 24.3 | 12.2 |
| chat-fling-live | GPUI | 296.0 | 331.0 | 67.7 | 60.5 | 22.9 | 86.8 | 39.5 |
| chat-fling-live | CA | 100.0 | 115.0 | 0.0 | 0.0 | 0.0 | 55.2 | 35.9 |
| media-grid-fling | GPUI | 430.0 | 432.0 | 52.2 | 113.6 | 70.0 | 95.2 | 32.2 |
| media-grid-fling | CA | 111.0 | 157.0 | 0.0 | 0.0 | 0.0 | 74.8 | 28.6 |

Graphics is “Owned physical footprint (unmapped) (graphics)”. Accelerator is “IOAccelerator (graphics)”. Raster is “CG Raster Data”. Each column uses DRT pages times the page size reported in that file. The processes continue rendering between the two tools, so vmmap can show a slightly different instantaneous footprint.

### Display drawables in GPUI snapshots

The rows labelled “CAMetalLayer Display Drawable” are a subset of IOSurface. Dimensions are pixels. These snapshots do not establish whether any particular allocation is redundant.

| Scene | Drawables | Dirty MiB |
| --- | --- | ---: |
| chatlist-hover-sweep | 3 × 960x2720 | 30.28 |
| sticker-grid-fling | 3 × 1040x2720 | 33.14 |
| chat-fling-live | 3 × 1920x2720 | 60.52 |
| media-grid-fling | 3 × 3600x2720 | 113.58 |

## Local Arena, separate from profiling

[Unmodified Arena output](arena.json). Medians over the default five paced runs, in MiB. Only a maintainer run on the reference machine determines a record. These figures use a different Mac and shader build from the reference setup.

| Scene | Active peak | Settled peak |
| --- | ---: | ---: |
| chatlist-hover-sweep | 145.517 | 145.7 |
| sticker-grid-fling | 228.189 | 230.3 |
| chat-fling-live | 310.876 | 306.3 |
| media-grid-fling | 391.642 | 384.4 |

## Reproduction

Command Line Tools here do not include the offline metal compiler. The GPUI build uses runtime_shaders, which can change compiler and driver memory. Both backends use one optimized SwiftPM native binary. Use the same build settings and display for a follow-up. The flags below are for this local CLT setup.

```sh
bash Devkit/gpui/build.sh --locked --features gpui_renderer_metal/runtime_shaders
export LOOM_BENCH=1
swift build --build-system native -c release --scratch-path .build/bench --product LoomLayoutBench --jobs 5
B="$(swift build --build-system native -c release --scratch-path .build/bench --product LoomLayoutBench --show-bin-path)/LoomLayoutBench"
"$B" --backend "$backend" --scenario "$scene" --loop 25
```

Run one scenario and backend at a time. Identify the child by its parent PID and exact backend and scenario arguments. Start footprint -v on that child at +15 seconds from parent launch, then run vmmap -summary immediately. The observed start times were +15.018 to +15.044 s for footprint and +15.099 to +15.174 s for vmmap. A sample can fall between frames or during scene recreation. Let the process finish before starting another pair.

The Arena command invoked the real Swift compiler via a temporary PATH wrapper outside the checkout that added only --build-system native --jobs 5 to swift build, including --show-bin-path.

```sh
tools/arena/arena run chatlist-hover-sweep sticker-grid-fling chat-fling-live media-grid-fling --backend gpui > gpui-memory/arena.json
```

In the text reports, local paths, process identifiers, timestamps, addresses, object and surface IDs and a randomized cache suffix were removed or replaced with file-local labels. Numeric region columns, page sizes, memory totals and category names were retained. The Arena JSON is byte-for-byte output from the command.
