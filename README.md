<p align="right"><a href="README.ko.md"><kbd>🌐 한국어</kbd></a></p>

<p align="center">
  <img src="docs/assets/Virdie_logo_on_green.png" alt="Virdie" width="440">
</p>

<p align="center">
  <strong>Track every stroke on Apple Watch. Relive your round on iPhone.</strong>
</p>

<p align="center">
  <samp>iPHONE &nbsp; + &nbsp; APPLE WATCH</samp> &nbsp; · &nbsp; <samp>TESTFLIGHT &nbsp; v1.4 (2)</samp>
</p>

<div align="center">

[Features](#features) · [Screenshots](#screenshots) · [Architecture](#architecture) · [VirdieAI](#virdieai)

</div>

> This repository showcases Virdie and our research. We keep the app source code, model weights and raw sensor data private.

## Features

| Feature | How it works |
|---|---|
| Swing detection | Rules analyze wrist motion from Core Motion on Apple Watch, filter out walking rhythms and suggest when to add a stroke. |
| Scorekeeping | Record strokes and putts by hole, check GPS distances to the front and back of the green, and access course data for the Chungcheong region of South Korea. |
| Group play | Join a shared game with an invite code and sync scores in real time through Firestore. |
| Scorecard sharing | Share a scorecard as an image or a web page. |
| Stats and widgets | Review round statistics and use Home Screen widgets, Live Activities and App Intents. |
| Backup | SwiftData and iCloud support backups, schema versioning and recovery. |

## Screenshots

These simulator screenshots show **TestFlight build v1.4 (2)** with sample courses, names and scores. The app interface is shown in Korean.

**iPhone**

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/iphone-home.png" width="240" alt="Home"><br><sub>Home</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-play.png" width="240" alt="Round tracking"><br><sub>Round tracking</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-scorecard.png" width="240" alt="Scorecard"><br><sub>Scorecard</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/iphone-stats.png" width="240" alt="Statistics"><br><sub>Statistics</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-range.png" width="240" alt="Range session"><br><sub>Range session</sub></td>
    <td align="center"><img src="docs/screenshots/iphone-live-activity.png" width="240" alt="Lock Screen Live Activity"><br><sub>Lock Screen Live Activity</sub></td>
  </tr>
</table>

**Apple Watch**

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/watch-round.png" width="200" alt="Strokes and distance to the green"><br><sub>Strokes and distance to the green</sub></td>
    <td align="center"><img src="docs/screenshots/watch-swing.png" width="200" alt="Swing detected · Add a stroke?"><br><sub>Swing detected · Add a stroke?</sub></td>
    <td align="center"><img src="docs/screenshots/watch-range.png" width="200" alt="Driving range"><br><sub>Driving range</sub></td>
  </tr>
</table>

## Architecture

The diagram shows the current app. VirdieAI is still in research.

```mermaid
flowchart LR
    W["watchOS · CoreMotion<br/>Swing detection · Stroke entry"] <-->|WatchConnectivity| P["iOS · SwiftUI<br/>SwiftData · Scoring"]
    P --> WG["Widget · Live Activity"]
    P <-->|App Check| F[("Firebase<br/>Firestore · Auth")]
    F --> WEB["Shared scorecard<br/>React + Vite"]
    P --> IC[("iCloud backup")]
```

## VirdieAI

[![VirdieAI — From first tee to final putt](docs/assets/virdieai/round-hero.svg)](docs/VirdieAI.md)

We’re developing **AI that uses wrist motion and course location to record your round from the first tee shot to the final putt.**

Motion looks at activity before and after a swing. Shot identifies potential strikes. Guard flags duplicates and movements that need a second look. We’re testing how well the system distinguishes ball strikes from swings without contact. The research models are not yet part of the app.

**[Explore the pipeline, evaluation results and product concepts →](docs/VirdieAI.md)**
