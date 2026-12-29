# Contributing to QuietSnow

Thank you for your interest in contributing to **QuietSnow** — whether through code, new universal pet actions, or original pixel companions!

## Ways to Contribute

### 1. Share Custom Pets & New Actions
You do not need to write Swift to contribute to QuietSnow:
- **Share a pet pack**: Create a folder or `.zip` following [`docs/PET_PACK_SPEC.md`](./docs/PET_PACK_SPEC.md) (or standard Codex Pets / Petdex V1 `8×9` / V2 `8×11` sheets), test it via the `+` button in the menu bar card, and share it via a **[Community Pet issue](../../issues/new?template=pet_submission.yml)** or **GitHub Discussions**.
- **Propose universal actions**: QuietSnow's cozy idle scenes and 4-edge behaviors are designed to work across companions. Share your ideas via **[Feature / Action Idea](../../issues/new?template=feature_action.yml)**.
- **Artwork licensing**: Please only submit original artwork or assets with clear permissive licenses (CC0, MIT, Public Domain) and proper attribution.

### 2. Code Contributions
QuietSnow is pure Swift + AppKit + Metal with zero third-party dependencies.

```bash
# Run the full unit test suite
swift test -j 1

# Build and sign a local Release QuietSnow.app
./Scripts/package.sh
open QuietSnow.app

# Run offscreen Metal / Quartz performance benchmarks
swift run -c release SnowLab benchmark
```

### Design Principles to Keep in Mind
- **Zero system permissions**: Never add features requiring Screen Recording, Accessibility, or Input Monitoring authorization.
- **Calm by default**: Keep visuals subtle and readable on both Light and Dark macOS appearances; auto-hide during fullscreen, Mission Control, and blackout screenshot overlays.
- **Low power & low memory**: Avoid infinite high-frequency animations or unnecessary background polling.
- **Keep `SnowCore` & `SnowPet` platform-agnostic**: Pure geometry and pet-pack specs make future cross-platform ports (such as Windows) straightforward.
