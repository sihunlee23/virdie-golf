<p align="right"><a href="VirdieAI.ko.md"><kbd>🌐 한국어</kbd></a></p>

![VirdieAI — From first tee to final putt. Automatic round recording.](assets/virdieai/round-hero.svg)

**VirdieAI combines wrist motion and course location to track a round from the first tee shot to the final putt.** The goal is to record strokes and shot locations on a hole-by-hole scorecard while you focus on playing.

We’re testing how well we can distinguish ball strikes from swings without contact. The designs below show how we envision the product working.

![VirdieAI modules — Shot detects potential strikes, Motion identifies activity, Guard reviews duplicates and uncertain shots, Tracking follows location and holes, Core syncs records, Analytics finds patterns, and Coach suggests drills.](assets/virdieai/module-tree.svg)

## How it works

![Motion and Shot analyze wrist signals in parallel. Guard reviews candidates. Core records each confirmed shot once and adds its location from Tracking.](assets/virdieai/recording-flow.svg)

**On the seventh hole, two practice swings and one ball strike should add just one stroke.** Here’s how assisted recording would handle that sequence.

| Stage | Modules | What happens |
|---|---|---|
| 01 · Detect | **Motion** · **Shot** | Both read wrist motion at 50 Hz. Motion identifies what the golfer was doing just before the swing. Shot finds possible swings and estimates the likelihood of contact. |
| 02 · Review | **Guard** | Guard filters out repeated transmissions of the same event. A second swing moments later remains a separate candidate for review on the watch. |
| 03 · Record | **Tracking** · **Core** | Tracking uses GPS and course maps to estimate the hole and shot location. Core adds each accepted shot once. Dismissing or ignoring the prompt leaves the score unchanged. |
| 04 · Reflect | **Analytics** · **Coach** | Analytics finds recurring patterns across rounds that cost strokes. Coach uses those findings to suggest what to practice next. |

Shot location means where the golfer played the shot. If GPS is unreliable, the confirmed stroke still counts and its location stays unconfirmed.

## Evidence

These results come from a separate research environment. **We have yet to measure recall and precision for ball strikes during real rounds.**

| Test | Result | Interpretation |
|---|---|---|
| False positives during everyday activities | **13 → 1** | Adding everyday activities to training reduced false positives across approximately 3.15 hours of [PAMAP2](https://doi.org/10.24432/C5NW2H) data. We held out each of the nine participants in turn. |
| Python and Swift agreement | **840 / 840** | Both implementations reached the same final decisions on a Mac for identical candidates from 12 simulated rounds. |
| Removing the impact signal | **54 / 54** | The model still classified all 54 simulated swings as strikes after we removed the synthetic impact. Swing motion alone can trigger a suggestion. |

Next, we’ll use video to label strikes and swings without contact, matching club and swing intensity. Misses will include strikes that never triggered a watch candidate.

![Long-term field targets — at least 99% recall and 99% precision for ball strikes, with zero required manual entries.](assets/virdieai/field-targets.svg)

**Recall** measures the share of actual strikes detected. **Precision** measures the share of detections that were actual strikes.

¹ The zero-entry target assumes 18 holes without situations requiring a separate ruling, such as penalties. We’ll also check whether every hole score is correct.

## Product vision

### Apple Watch · During play

![Apple Watch concepts — automatic shot recording, moving to the next hole and finishing a round.](assets/virdieai/watch-autonomous-wireframes.png)

Check the current hole, stroke count and distance to the green at a glance. In automatic mode, the watch would ask you to review only uncertain shots.

### iPhone · After the round

![iPhone concepts — round history, hole-by-hole scorecard and a map showing shot locations in order.](assets/virdieai/iphone-autonomous-wireframes.png)

Select a hole on the scorecard to see where you played each shot, follow the sequence on a map and correct any mistakes.

## Roadmap

| Stage | What we need to verify |
|---|---|
| **01 · Strike validation — current** | Record continuously, including periods without detections. Measure misses and false positives against video from sessions on separate days. |
| 02 · Assisted recording | Verify that each shot accepted on Apple Watch counts exactly once. Measure response time and battery use. |
| 03 · Automatic recording | Check whether recording shots and putts automatically reduces manual corrections. |
| 04 · Full-round tracking | Automate the start, hole transitions and finish, then check the complete record across all 18 holes. |
| 05 · Personal coaching | Let golfers inspect the patterns in their history and see why each drill was recommended. |

[← Virdie home](../README.md)
