# Working on Car Dashboard

Read [README.md](README.md) for the app's purpose and development setup.
Check the source and project settings before assuming a design is implemented.

## Local changes

- Inspect both staged and unstaged changes. Preserve the owner's work and
  leave your edits unstaged. The owner handles commits, pushes and GitHub
  changes unless explicitly delegated.
- Keep changes small enough for one person to maintain. Prefer Xcode defaults
  and Apple tools. Introduce dependencies or scripts only for a concrete need.

## Xcode and SwiftUI

- Edit the JSON `project.xcproj` with Xcode or `xcrun xcodeproj`. Use
  synchronized folders and shared schemes so a fresh clone builds without
  per-user Xcode settings.
- Set the minimum iOS version, marketing version and build number in
  [App.xcconfig](App.xcconfig). All three targets inherit these settings.
- Use the [development commands](README.md#development) from the repository
  root. Keep Zed tasks thin and share the scripts with terminal users.
- Handle connections and signal decoding in each data source. Give SwiftUI
  views a common model so they stay independent of the adapter.
- Keep diagnostics read-only unless explicitly asked to change vehicle state.
  Use synthetic or anonymized test data. Keep raw captures, vehicle identifiers
  and location history out of Git.

## Verification and delivery

- Reuse a running simulator and incremental builds between edits. Prefer
  SwiftUI previews for isolated layout checks. Relaunch only when needed.
- Run checks relevant to the change. Report what passed and what still needs
  a simulator, iPhone, adapter or vehicle. Update the README when build,
  test or distribution commands change.
- Require passing checks on approved changes before TestFlight delivery.
  Keep signing credentials out of Git and untrusted builds. Get approval
  before incurring costs or releasing publicly.
- Distinguish a successful build, an App Store Connect upload and a verified
  installation on the phone when reporting results.
