# Audio Share: Explorer-restart tray fix

This fork is based on upstream Audio Share v0.3.4, commit `342751fe675367483170b002ec6054e243966dc0`.

## Change

The Windows GUI now handles Windows' registered `TaskbarCreated` notification. When Explorer rebuilds the notification area, Audio Share calls its existing `ShowNotificationIcon(TRUE)` function again. The handler does not stop, restart, recreate, or reconfigure the audio server.

Application changes are limited to `server-mfc/audio-share-server/CMainDialog.cpp` and `CMainDialog.h`. The remaining additions are the dedicated Windows build workflow, this note, and the regression test. Networking, audio capture, configuration and startup behavior are unchanged.

The dedicated workflow uses the dependency-manager commit pinned by the upstream release workflow. It uses the Windows runner's pkg-config tool instead of an expired MSYS2 package URL in that old build recipe; this does not change the pinned application libraries. This is a custom community build, not a publisher-signed release. Keep normal Windows security protections enabled. No private account data or application configuration is part of this repository or build.

## Real Windows regression test

With exactly one AudioShareServer instance running, and no connected streaming client:

```powershell
powershell -NoProfile -File tests/Test-TrayRecovery.ps1 -ProbeOnly
powershell -NoProfile -File tests/Test-TrayRecovery.ps1 -AllowIconRemoval
```

The test identifies Audio Share's own dialog, removes only its notification icon (simulating Explorer losing its notification area), and delivers the actual registered `TaskbarCreated` message. It requires the icon to return while the same process, server listener and configuration remain unchanged. It never restarts Explorer. Run it deliberately: on an unpatched version, the test leaves the icon missing and exits with code 1.

The unmodified v0.3.4 executable failed this test: icon not restored, same process still listening, configuration unchanged. Runtime verification of a new artifact must be performed separately from compilation.

## Installation and rollback

Back up the existing executable and configuration. When no client is connected, exit only Audio Share, replace its executable with the tested build, and reopen it using the same settings and launch arguments. Preserve the existing startup registration and tray-folder assignment. Re-run the regression test and verify the visible folder icon. To undo, stop Audio Share and restore the backed-up executable. Installing a build alone does not prove the regression test passed.
