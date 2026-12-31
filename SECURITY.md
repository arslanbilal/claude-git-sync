# Security

Claude Git Sync handles whole conversations, which can contain anything typed or pasted into Claude, and it can switch
between saved Claude sign-ins. Please report problems privately, not in a public issue.

## Reporting a vulnerability

Open the repository's [Security tab](https://github.com/sefagurel/claude-git-sync/security) and choose **Report a
vulnerability**. The report stays private between you, the maintainer and anyone they add to it.
Include:

- what could happen, and to whom,
- the steps to reproduce it, with the app version (Settings → Macs) and the macOS version.

Don't include real conversations, tokens or passwords; the app's logs can contain folder names, repository addresses
and session titles, so look through them before you attach them.

## Supported versions

Fixes go into the latest release only. The released app updates itself; if you built it from source, pull and build again.

## What matters most

- Conversations reaching a repository that others can read, or a server other than the chosen one.
- Reading or leaking Claude sign-ins or git credentials.
- A repository's content making the app write outside Claude's folders or run something.
- An update being installed without a valid signature.
