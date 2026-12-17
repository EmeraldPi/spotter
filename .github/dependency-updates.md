# Weekly playback updates

Publish the workflow **with or after** the AetherEngine 7.83.1 upgrade. It expects that disclosure layout. In Settings → Actions → General, allow GitHub Actions to create pull requests if repository policy permits. No personal token or signing key is needed. The workflow does not approve or merge PRs.

On Mondays at 10:23 UTC (or **Actions → Weekly playback dependencies → Run workflow** on `main`), GitHub checks the latest stable AetherEngine release and resolves compatible transitive updates. An open `automation/playback-` PR pauses further updates. Even an unchanged check uses a macOS runner.

The read-only job checks the package tests, repository rules, license texts and unsigned device Release builds on Xcode 27.3. A separate Linux job rebuilds the edits from validated lockfile data and publishes a branch and PR. It does not execute the updated packages. No update means no PR.

Review upstream changes and licensing before merging. Run the local simulator and release gates in `AGENTS.md` and check live playback and Multiview. Don't rely on a bot PR triggering other workflows. Merging to `main` triggers Xcode Cloud.

If the check fails, inspect the Actions log. Changed package graphs, origins, license texts, LibDovi changes (its bundled version is disclosed separately), inconsistent pins or unfamiliar file layouts require manual review. If `main` advanced, rerun against its new tip. If the runner image drops Xcode 27.3, update `DEVELOPER_DIR` after checking the replacement SDK.

Run `python3 -I scripts/test-dependency-update.py` from the repository root for offline tests. `python3 -I scripts/dependency-update.py prepare VERSION` edits the two direct pins in a disposable resolution copy. `python3 -I scripts/dependency-update.py apply < lockfiles.json` takes a JSON array of Xcode and SwiftPM lockfiles, in that order, and updates a clean copy of the original checkout.
