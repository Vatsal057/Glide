# Upgrading the classic haptic patterns to waveforms

Soft Tick, Tap, Knock, Heavy Impact, Double Tap, Triple Buzz, Rising, Falling and Heartbeat are still built from the four stock clicks (`HapticPattern.steps`). Coin Drop, Rebound, Fireworks and Spring use custom waveforms instead (`WaveSegment`, in `Sources/App/Internal/HapticEngine.swift`). This guide explains how to move each classic pattern over.

## How it works

- A pattern plays as a waveform when `HapticPattern.segments` returns non-nil and the private API loaded (`HapticEngine.waveformsAvailable`). Otherwise it plays `steps`.
- One `WaveSegment` is one actuation: a Gaussian `click` (0…255) plus up to 5 sine `tones` (`kHz`, `amp` 0…1), then `gapAfterMS` of silence.
- Firmware limits (decoded from the bytes the framework sends): click ≤ 8 ms, each tone ≤ 10.6 ms, frequency 94 Hz to 8 kHz. Out-of-range values get clipped silently.
- Segments chain into a continuous tone: each actuate call blocks until the previous waveform ends, about 10.7 ms. To hold a tone for N ms, repeat its segment N/10.7 times.
- Amplitudes are written at gain 1. The **Pattern strength** slider multiplies them by 1–8×, clamped to the hardware ceiling. Keep gain-1 values near the existing ones (clicks ≤ 70, tone amps ≤ 0.3) so the slider still has headroom.

## Steps for each pattern

1. In `HapticPattern.segments`, return a new `WaveSegment.<name>` for the pattern.
2. Write the timeline as a `static let` next to `coinDrop` and the others. Keep the old `steps` as the fallback.
3. Update the comment on the slider's `RowLabel` in `GeneralTab.swift`, so it lists every pattern the slider affects.
4. Build (`./build.sh`), then run `build/Glide.app/Contents/MacOS/Glide --test-click-haptics`.
   **Note:** that test expects `.knock` to fire 1 pulse and `.heavyImpact` to fire 3. If you convert either of those, change its expected count to `segments!.count`, as step 6 of the test does.
5. Try it on the pad (finger resting) and tune by feel.

## Recipes

| Feel | Recipe |
|---|---|
| Crisp tick | one segment: `click` 20–35, no tone |
| Soft tap with body | `click` 35 + one 120–150 Hz tone, amp 0.05–0.1 |
| Heavy thud | `click` 70 + a 94 Hz tone (amp 0.25), then 2 more 94 Hz segments fading out (0.12, 0.05) |
| Smooth / no edge | no `click`. Start the first segment at about 60% amplitude |
| Ring / decay | repeat a tone, multiplying amp by 0.85–0.9 each segment |
| Metallic | add overtones at 2.76× and 5.4× the base frequency, fading faster (×0.7 and ×0.55 per segment) |
| Rising / falling | sweep frequency 120→320 Hz (or back down) and ramp amplitude over 20–30 segments |
| Bounce rhythm | gaps shrinking ×0.7 per bounce, strength falling ×0.72 |
| Buzz | 200–250 Hz tone held 3–5 segments. Fingers are most sensitive around 150–250 Hz |
| Audible shimmer | 1–2 kHz tones. These are heard from the glass more than felt |

## Suggested mappings

| Pattern | Waveform idea |
|---|---|
| Soft Tick | `click` 20 + 3.6 kHz tone, amp 0.01 (Apple's own trick for a crisp edge) |
| Tap | `click` 35 + 140 Hz tone, amp 0.08, one segment |
| Knock | `click` 70 + 110 Hz tone, amp 0.15, plus one fading segment |
| Heavy Impact | three Heavy-thud recipes, 45 ms apart |
| Double Tap | Tap, 90 ms gap, Tap |
| Triple Buzz | three 220 Hz buzzes, 3 segments each, 30 ms gaps |
| Rising | 25-segment sweep up, 120→300 Hz, amp 0.02→0.15 |
| Falling | the reverse sweep, ending in a soft 94 Hz thud |
| Heartbeat | thud (strong), 120 ms gap, smaller thud, 400 ms rest. Lub-dub, not two equal knocks |

## Cautions

- `steps` must stay: it's the fallback on pads without the private API.
- Default event assignments (`HapticEvent.defaultPattern`) use these patterns. Users will notice changes, so record any feel change in the CHANGELOG.
- Long patterns hold `pulseLock` during each blocking call, so a texture pulse on the multitouch thread can wait up to ~10 ms. Keep event haptics short (< 300 ms). Only showcase patterns should run long.
