# Contributing to TeleHero

Thanks for taking a look. TeleHero is in active development, and Edit Studio is beta. The [README](README.md) covers setup and feature boundaries.

## Report a problem

Open an [issue](https://github.com/tsotannde/TeleHero/issues) with:

- A short description of what happened and what you expected.
- Your device model, OS version, and whether you used a simulator or physical hardware.
- Steps to reproduce, including the active mode: scripting, practice, recording, or Edit Studio.
- For editing issues, the source format, orientation, approximate duration, and export settings.
- A small sample or screenshot if useful. Remove personal information and use recordings you have permission to share.

## Propose a change

For a substantial feature or architecture change, open an issue first to discuss scope. For a focused fix, fork the repository, create a branch, and submit a pull request explaining the problem, the change, and how you checked it.

Keep changes focused. Preserve existing scripts, takes, and editing drafts; failed imports or exports should not destroy recoverable work. Keep core media processing local. Do not commit signing keys, provisioning profiles, credentials, device recordings, or build output.

## Verify your work

Build the TeleHero scheme and run the checks relevant to the area you changed. Existing media checks are listed in the README. Describe exactly what you verified, including device and OS when applicable.

For capture changes, test on supported physical hardware. A simulator launch or generated-video check does not establish live camera behavior. For editor changes, check preview/export consistency and reopening a saved draft. For UI changes, check compact and wide layouts, portrait/landscape, and accessibility labels.

Include remaining limitations in the pull request. Do not present planned Creator features or unverified hardware support as available functionality.
