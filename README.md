# GitHub Traffic

A KDE Plasma 6 widget that shows views, clones, stars and referrers for your
GitHub repositories, on the desktop or in a panel.

GitHub only keeps 14 days of traffic. The widget saves each day it fetches, so
longer periods (30 or 90 days) fill in the longer it runs. It also notifies you
when someone opens an issue or pull request, and can make a repository public,
private or archived.

<p>
  <img src="docs/views.png" width="360" alt="The widget's Views tab: totals for views, clones and stars with their change, a daily bar chart with one day's counts shown on hover, and a list of repositories with small daily charts">
  <img src="docs/repos.png" width="360" alt="The widget's Repos tab: each repository's status (public, private, archived) and stars, with a confirmation bar asking whether to archive one">
</p>

<sub>Screenshots use demo data.</sub>

## Requirements

- KDE Plasma 6
- Python 3 (standard library only)
- [GitHub CLI](https://cli.github.com/) logged in (`gh auth login`), or a token
  in `GH_TOKEN` / `GITHUB_TOKEN`. Changing a repository's status needs the
  `repo` scope, which `gh auth login` grants by default.

Traffic is only visible to people with push access to a repository, and status
changes need admin rights on it.

## Install

```sh
kpackagetool6 -t Plasma/Applet -i package
```

Then right-click the desktop → **Enter Edit Mode** → **Add Widgets…**, search
for **GitHub Traffic** and drag it onto the desktop or a panel.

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
- **Repos**: every repository the widget follows, with or without traffic, and
  whether it is public, private or archived. Its ⋮ menu (or a right-click) makes
  it public or private, archives or unarchives it, or opens it on GitHub. Each
  change asks first and says what it does: making a repository private drops
  its stars and watchers, and an archived repository is read-only, so it has to
  be unarchived before its visibility can change.

## Notifications

Every 5 minutes (and on each refresh) the widget checks the repositories it
follows for new issues and pull requests. The check reads only the newest
issues, and asks GitHub whether they changed since last time; unchanged replies
do not count against your API rate limit. Ones opened by someone else show up as Plasma notifications;
click one to open it on GitHub. Your own are not announced, and neither is
anything that was already there when the widget first checked a repository.
More than three at once arrive as a single summary. Archived repositories are
not checked.

The **Activity** tab lists everything announced in the last 30 days, newest
first; click one to open it. Until you open that tab, the widget's icon shows a
badge with the number not seen yet, and the tab has a red "!".

In a panel it shows the period's view count; click it for the full view. Middle-click refreshes.

## Settings

| Setting | Default |
|---|---|
| Repositories | All non-fork repositories you own. Or a comma-separated list of `owner/repo` and `owner/*` patterns. |
| Include forks | Off |
| Period | 14 days (7, 14, 30 or 90) |
| Refresh every | 30 minutes |
| Hide repositories with no traffic | On (Views and Clones tabs; Repos lists all) |
| Notifications: new issues and pull requests by others | On |
| Check for them every | 5 minutes (2–60) |

## Data

- Saved history: `~/.local/share/plasma-github-traffic/history.json`, readable
  only by you. It also keeps, per repository, when the newest issue or pull
  request was opened, so nothing is announced twice.
- The token is read from `gh auth token` on each refresh and is never stored by the widget.

The fetching and history logic is in `package/contents/code/github_traffic.py`,
which can also be run on its own:

```sh
python3 package/contents/code/github_traffic.py --days 14 | python3 -m json.tool
python3 package/contents/code/github_traffic.py --offline   # saved history only
python3 package/contents/code/github_traffic.py --alerts-only   # new issues and pull requests only
python3 package/contents/code/github_traffic.py --set-visibility owner/repo private
python3 package/contents/code/github_traffic.py --set-archived owner/repo true
```
