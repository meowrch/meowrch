# Migrations

Migration scripts for `update-meowrch`.

## Why here

`update-meowrch` used to look for migrations only among the assets attached to a
GitHub release. Uploading an asset is a manual step, so forgetting it made a
release invisible to every user: `update-meowrch check` only considers versions
that ship a migration, and a version without one is skipped silently.

Keeping the script in the repository, next to the code it migrates, means the
tag itself carries everything the updater needs. `update-meowrch` checks this
directory first and still accepts release assets for older releases.

## Naming

| File | Type | What update-meowrch does |
| :--- | :--- | :--- |
| `migrate_to_<version>.py` | full | Unpacks the release tarball, drops the script inside it and runs it from there, so the migration can copy `home/` out of the release tree. |
| `migrate_to_<version>_light.py` | light | Downloads this file alone and runs it. Everything else it needs must be fetched over the network. |

Both are found by exact filename, so `<version>` must match the release tag
exactly (`4.2.0`, not `v4.2.0`). If both exist, the light one wins.

## Writing one

Start from [`misc/migration_base.py`](../misc/migration_base.py). It provides
logging, `PackageManager`, `GitHubSync` and the two mandatory guards.

A light migration cannot import it — only one file is downloaded — so inline the
helpers instead. Keep the two copies in sync.

Every migration must:

1. Call `check_called_from_update_script()` and `check_meowrch_tools_updated()`
   before touching anything. The first refuses to run outside `update-meowrch`.
2. **Not** write `version`. The updater advances it after the script exits 0.
3. Be idempotent. A failure leaves the version unchanged and the user is told to
   re-run, so every step has to tolerate state it already applied.
4. Ask for consent once, at the start, if it is destructive. Nothing else may
   prompt: the update checker can launch this unattended.

`update-meowrch` snapshots `~/.config` and pawlette state to
`~/.local/state/meowrch/backups/` before running either kind, and prints the
archive path when it finishes or fails. Set `MEOWRCH_SKIP_BACKUP=1` to opt out.

## Testing locally

```bash
MEOWRCH_UPDATE_RUNNER=1 python3 migrations/migrate_to_<version>_light.py
```

Without `MEOWRCH_UPDATE_RUNNER` the guard refuses to run, which is intended.

The `Release migration check` workflow runs on every tag and fails the release
when the migration is missing, does not compile, or lacks the runner guard.
