# Verti — Agent & Repository Conventions

## Stack
- **Framework**: Flutter (cross-platform: Windows, macOS, Linux, iOS, Android, Web)
- **Media Playback**: `media_kit` (`media_kit`, `media_kit_video`, `media_kit_libs_video`)
- **Language**: Dart

## Directory Ownership & Parallel Worker Rules
Future parallel or `/swarm` workers **must** stay within non-overlapping directories to prevent merge conflicts:
- `lib/models/` — immutable domain models and serialization
- `lib/data/` — repository interfaces, mock/network data sources, and pagination logic
- `lib/screens/` — screens and screen-scoped UI widgets (e.g., `lib/screens/widgets/`)
- `test/` — unit and widget tests mirroring the `lib/` directory structure

Workers must not modify files outside their assigned directory slice.

## Single-Owner Files
The following files and directories are **single-owner** and must only be modified by a designated coordinator/owner (never concurrently by parallel workers):
- `pubspec.yaml`
- `pubspec.lock`
- Native & web platform runner folders:
  - `android/`
  - `ios/`
  - `windows/`
  - `macos/`
  - `linux/`
  - `web/`

Keep `pubspec.yaml` minimal and avoid modifying generated native platform runner files unless explicitly required by a platform integration task. Do not commit large binary media files to the repository.

## Verification Gates
All changes must pass both verification gates cleanly before completion:
1. `dart analyze` (zero errors and zero warnings)
2. `flutter test` (all unit and widget tests passing)
