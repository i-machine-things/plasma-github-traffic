# GitHub Traffic

A KDE Plasma 6 widget that shows views, clones, stars and referrers for your
GitHub repositories, on the desktop or in a panel.

GitHub only keeps 14 days of traffic. The widget saves each day it fetches, so
longer periods (30 or 90 days) fill in the longer it runs.

## Requirements

- KDE Plasma 6
- Python 3 (standard library only)
- [GitHub CLI](https://cli.github.com/) logged in (`gh auth login`), or a token
  in `GH_TOKEN` / `GITHUB_TOKEN`

Traffic is only visible to people with push access to a repository.

## Install

```sh
kpackagetool6 -t Plasma/Applet -i package
```

Then right-click the desktop or a panel → **Add or Manage Widgets** → **GitHub Traffic**.

Update after changing the source:

```sh
kpackagetool6 -t Plasma/Applet -u package
```

Remove:

```sh
kpackagetool6 -t Plasma/Applet -r io.github.imachinethings.githubtraffic
```

## What it shows

- **Views, Clones**: totals for the period. Once a full previous period is saved
  for every repository shown, each total shows its change (▲/▼ and %). Unique
  counts are GitHub's exact figure for its own 14-day window; for other periods
  they are sums of daily uniques, shown as "up to" (and ≤ in the list), or
  "partial" (– in the list) while part of the period is not saved.
- **Stars**: the current count, with the absolute change (+/−) since the day
  before the period, once every repository has a star count saved from the
  same day at or before it.
- **Daily chart**: hover a bar for the date and counts.
- **Repository list**: sorted by the selected tab. Click a row to open its
  GitHub traffic page. 🔒 marks private repositories.
- **Referrers**: where visitors came from, across all repositories (GitHub's
  last 14 days).

In a panel it shows the period's view count; click it for the full view. Middle-click refreshes.

## Settings

| Setting | Default |
|---|---|
| Repositories | All non-fork repositories you own. Or a comma-separated list of `owner/repo` and `owner/*` patterns. |
| Include forks | Off |
| Period | 14 days (7, 14, 30 or 90) |
| Refresh every | 30 minutes |
| Hide repositories with no traffic | On |

## Data

- Saved history: `~/.local/share/plasma-github-traffic/history.json`
- The token is read from `gh auth token` on each refresh and is never stored by the widget.

The fetching and history logic is in `package/contents/code/github_traffic.py`,
which can also be run on its own:

```sh
python3 package/contents/code/github_traffic.py --days 14 | python3 -m json.tool
python3 package/contents/code/github_traffic.py --offline   # saved history only
```
