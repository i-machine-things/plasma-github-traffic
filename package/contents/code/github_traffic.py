#!/usr/bin/env python3
"""Fetch GitHub repository traffic and print a JSON summary for the widget.

GitHub only keeps 14 days of traffic, so every fetch is merged into a local
history file. That lets the widget show longer periods once it has been
running for a while.

Always prints one JSON object on stdout and exits 0, so the QML side only has
to parse stdout. Problems go in the "error" / "warnings" fields.
"""

import argparse
import datetime as dt
import fcntl
import fnmatch
import functools
import http.client
import json
import os
import shutil
import socket
import subprocess
import sys
import threading
import urllib.parse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

API_HOST = "api.github.com"
API_WINDOW_DAYS = 14
ALERT_KEEP_DAYS = 30
HISTORY_VERSION = 1


def data_dir():
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    path = os.path.join(base, "plasma-github-traffic")
    os.makedirs(path, mode=0o700, exist_ok=True)
    os.chmod(path, 0o700)  # also tighten a folder made before this was set
    return path


# --------------------------------------------------------------------------
# GitHub access
# --------------------------------------------------------------------------

class GitHubError(Exception):
    pass


def get_token():
    for var in ("GH_TOKEN", "GITHUB_TOKEN"):
        if os.environ.get(var):
            return os.environ[var]
    gh = shutil.which("gh")
    if not gh:
        raise GitHubError("GitHub CLI (gh) not found. Install it and run: gh auth login")
    try:
        out = subprocess.run([gh, "auth", "token"], capture_output=True, text=True, timeout=20)
    except subprocess.TimeoutExpired:
        raise GitHubError("gh auth token timed out (is the keyring locked?)")
    token = out.stdout.strip()
    if out.returncode != 0 or not token:
        raise GitHubError("Not logged in to GitHub. Run: gh auth login")
    return token


# Name lookups can stall for seconds on some networks; look each host up once
# per run instead of once per request.
socket.getaddrinfo = functools.lru_cache(maxsize=16)(socket.getaddrinfo)


class Client:
    """Minimal GitHub REST client with one keep-alive connection per thread."""

    def __init__(self, token):
        self.headers = {
            "Authorization": "Bearer " + token,
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "plasma-github-traffic",
        }
        self.local = threading.local()

    def _connection(self, fresh=False):
        conn = getattr(self.local, "conn", None)
        if conn is None or fresh:
            if conn is not None:
                conn.close()
            conn = self.local.conn = http.client.HTTPSConnection(API_HOST, timeout=30)
        return conn

    def get(self, path):
        return self.request("GET", path)

    def get_if_changed(self, path, etag):
        """GET with If-None-Match: (None, "", etag) when unchanged. GitHub does
        not count such 304 replies against the rate limit."""
        return self.request("GET", path, etag=etag, want_etag=True)

    def request(self, method, path, body=None, etag=None, want_etag=False):
        if path.startswith("http"):
            parts = urllib.parse.urlsplit(path)
            path = parts.path + ("?" + parts.query if parts.query else "")
        payload = json.dumps(body).encode() if body is not None else None
        headers = dict(self.headers, **({"Content-Type": "application/json"} if payload else {}))
        if etag:
            headers["If-None-Match"] = etag
        # Only reads are retried; a change is sent once.
        for attempt in range(2 if method == "GET" else 1):
            conn = self._connection(fresh=attempt > 0)
            try:
                conn.request(method, path, body=payload, headers=headers)
                resp = conn.getresponse()
                body = resp.read()
                break
            except (http.client.HTTPException, ConnectionError) as e:
                if attempt or method != "GET":
                    raise GitHubError("Network error: %s" % e)
            except OSError as e:
                conn.close()
                raise GitHubError("Network error: %s" % (e.strerror or e))
        if resp.status >= 400:
            try:
                msg = json.loads(body).get("message", "")
            except ValueError:
                msg = ""
            raise GitHubError(("HTTP %d %s" % (resp.status, msg)).strip())
        if want_etag:
            if resp.status == 304:
                return None, "", etag
            return json.loads(body), resp.getheader("Link", ""), resp.getheader("ETag", "")
        return json.loads(body), resp.getheader("Link", "")

    def get_all(self, path):
        items, url = [], path
        while url:
            page, link = self.get(url)
            items.extend(page)
            url = None
            for part in link.split(","):
                if 'rel="next"' in part:
                    url = part[part.find("<") + 1:part.find(">")]
        return items


# --------------------------------------------------------------------------
# History file
# --------------------------------------------------------------------------

class HistoryError(Exception):
    pass


def valid_record(r):
    """A saved repository record has the shapes summarize() reads."""
    if not isinstance(r, dict):
        return False
    for key in ("views", "clones", "stars", "meta", "windowUniques", "windows"):
        if not isinstance(r.get(key, {}), dict):
            return False
    for kind in ("views", "clones"):
        for v in r.get(kind, {}).values():
            if not (isinstance(v, list) and len(v) == 2 and all(isinstance(n, int) for n in v)):
                return False
    return (all(isinstance(n, int) for n in r.get("stars", {}).values())
            and isinstance(r.get("referrersFetched", ""), str)
            and isinstance(r.get("lastIssue", ""), str)
            and isinstance(r.get("issuesEtag", ""), str))


class History:
    """The saved history. A file that cannot be read is left untouched: the
    run reports it instead of starting over and overwriting it."""

    def __init__(self):
        self.path = os.path.join(data_dir(), "history.json")
        self.lock_file = open(os.path.join(data_dir(), "history.lock"), "w")
        fcntl.flock(self.lock_file, fcntl.LOCK_EX)
        try:
            self.data = self._load()
        except HistoryError:
            self.close()
            raise

    def _load(self):
        try:
            with open(self.path) as f:
                os.fchmod(f.fileno(), 0o600)  # also tighten a file saved before this was set
                data = json.load(f)
        except FileNotFoundError:
            data = {}
        except (OSError, ValueError) as e:
            raise HistoryError("Could not read %s: %s" % (self.path, e))
        if not (isinstance(data, dict) and isinstance(data.get("repos", {}), dict)
                and isinstance(data.get("alerts", []), list)
                and all(valid_record(r) for r in data.get("repos", {}).values())):
            raise HistoryError("%s is not a traffic history file" % self.path)
        for r in data.get("repos", {}).values():
            if not isinstance(r.get("referrers", []), list):
                r["referrers"] = []  # saved as {} by the first version
        self.data = data
        self.data.setdefault("version", HISTORY_VERSION)
        self.data.setdefault("login", "")
        self.data.setdefault("lastFetch", "")
        self.data.setdefault("coverageStart", "")
        self.data.setdefault("latestDate", "")
        self.data.setdefault("repos", {})
        return self.data

    def repo(self, full_name):
        r = self.data["repos"].setdefault(full_name, {})
        for key in ("views", "clones", "stars", "meta", "windowUniques"):
            r.setdefault(key, {})
        r.setdefault("referrers", [])
        return r

    def save(self):
        # Owner-only: the file names private repositories.
        tmp = self.path + ".tmp"
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w") as f:
            json.dump(self.data, f, separators=(",", ":"))
        os.replace(tmp, self.path)

    def close(self):
        fcntl.flock(self.lock_file, fcntl.LOCK_UN)
        self.lock_file.close()


# --------------------------------------------------------------------------
# Repo selection
# --------------------------------------------------------------------------

def parse_patterns(text):
    return [p.strip() for p in (text or "").replace("\n", ",").split(",") if p.strip()]


def is_selected(meta, login, patterns, include_forks):
    """meta: {fullName, owner, fork, canPush}"""
    if not meta.get("canPush"):
        return False
    full = meta["fullName"].lower()
    if not patterns:
        return meta["owner"].lower() == login.lower() and (include_forks or not meta["fork"])
    for p in patterns:
        pl = p.lower()
        wildcard = any(c in pl for c in "*?[")
        if not wildcard and full == pl:
            return True
        if wildcard and fnmatch.fnmatchcase(full, pl) and (include_forks or not meta["fork"]):
            return True
    return False


# --------------------------------------------------------------------------
# Fetch
# --------------------------------------------------------------------------

def day_of(timestamp):
    return timestamp[:10]


def valid_referrers(records):
    """GitHub's referrer list, or None if it is not the documented shape."""
    if not isinstance(records, list):
        return None
    for r in records:
        if not (isinstance(r, dict) and isinstance(r.get("referrer"), str)
                and isinstance(r.get("count", 0), int) and isinstance(r.get("uniques", 0), int)):
            return None
    return records


def valid_issues(records):
    """GitHub's issue list (pull requests included), or None if malformed."""
    if not isinstance(records, list):
        return None
    for r in records:
        if not (isinstance(r, dict) and isinstance(r.get("created_at"), str)
                and isinstance(r.get("number"), int) and isinstance(r.get("title"), str)
                and isinstance(r.get("html_url"), str) and isinstance(r.get("user"), dict)):
            return None
    return records


def read_issues(client, full, last, etag=None, max_pages=10):
    """(items, etag): issues and pull requests, newest first, back to the last
    one already seen. items is None when the newest page has not changed.

    A first check (last is None) only needs the newest page to set the mark.
    """
    url = "/repos/%s/issues?state=all&sort=created&direction=desc&per_page=50" % full
    page, link, new_etag = client.get_if_changed(url, etag if last is not None else None)
    if page is None:
        return None, etag
    items = []
    for n in range(max_pages):
        if n:
            page, link = client.get(url)
        if valid_issues(page) is None:
            return page, ""  # reported as malformed by the caller
        items.extend(page)
        if last is None or not page or min(r["created_at"] for r in page) <= last:
            break
        url = next((part[part.find("<") + 1:part.find(">")]
                    for part in link.split(",") if 'rel="next"' in part), None)
        if not url:
            break
    return items, new_etag


def record_alerts(history, alerts):
    """Keep announced items for the widget's Activity tab (ALERT_KEEP_DAYS)."""
    now = dt.datetime.now(dt.timezone.utc)
    found = now.isoformat(timespec="seconds")
    cutoff = (now - dt.timedelta(days=ALERT_KEEP_DAYS)).isoformat(timespec="seconds")
    kept = [a for a in history.data.get("alerts", []) if a.get("found", "") >= cutoff]
    seen = {(a.get("repo"), a.get("number")) for a in kept}
    for a in alerts:
        if (a["repo"], a["number"]) not in seen:
            kept.append(dict(a, found=found))
    history.data["alerts"] = kept[-200:]


def merge_issues(h, res, login, full, warnings, alerts):
    """Fold one repository's issue check into its history; collect alerts."""
    if "issuesError" in res:
        warnings.append("%s issues: %s" % (full, res["issuesError"]))
    elif res.get("issues") is not None:
        if valid_issues(res["issues"]) is None:
            warnings.append("%s issues: unexpected reply from GitHub" % full)
        else:
            alerts.extend(new_issues(h, res["issues"], login, full))
            h["issuesEtag"] = res.get("issuesEtag") or ""


def new_issues(h, records, login, full):
    """Issues and pull requests opened since the last check, by someone else.

    The first check of a repository only records where it stands, so turning
    the widget on does not announce everything already there.
    """
    last = h.get("lastIssue")
    newest = max((r["created_at"] for r in records), default=last or "")
    if last is None:
        h["lastIssue"] = newest or dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        return []
    h["lastIssue"] = max(last, newest)
    fresh = [r for r in records
             if r["created_at"] > last and (r["user"].get("login") or "").lower() != login.lower()]
    return [{
        "repo": full,
        "name": full.split("/")[-1],
        "number": r["number"],
        "title": r["title"],
        "url": r["html_url"],
        "author": r["user"].get("login") or "",
        "kind": "pr" if "pull_request" in r else "issue",
        "created": r["created_at"],
    } for r in sorted(fresh, key=lambda r: r["created_at"])]


def fetch(history, args, warnings, alerts):
    client = Client(get_token())
    user, _ = client.get("/user")
    login = user["login"]
    history.data["login"] = login

    repos = client.get_all(
        "/user/repos?per_page=100&affiliation=owner,collaborator,organization_member")
    today = dt.datetime.now(dt.timezone.utc).date().isoformat()

    selected = []
    for r in repos:
        perms = r.get("permissions") or {}
        h = history.repo(r["full_name"])
        old_id = h["meta"].get("id")
        created = (r.get("created_at") or "")[:10]
        if old_id is not None and old_id != r.get("id"):
            # A new repository under a deleted one's name: its traffic is not ours.
            del history.data["repos"][r["full_name"]]
            h = history.repo(r["full_name"])
        elif old_id is None and created:
            # Saved before ids were kept: any day before this repository was
            # created belongs to an earlier one with the same name.
            for kind in ("views", "clones", "stars"):
                for d in [d for d in h[kind] if d < created]:
                    del h[kind][d]
        meta = {
            "id": r.get("id"),
            "fullName": r["full_name"],
            "name": r["name"],
            "owner": r["owner"]["login"],
            "fork": bool(r.get("fork")),
            "private": bool(r.get("private")),
            "archived": bool(r.get("archived")),
            "url": r["html_url"],
            "created": created,
            "canPush": bool(perms.get("push") or perms.get("admin")),
            "admin": bool(perms.get("admin")),
        }
        h["meta"] = meta
        h["stars"][today] = r.get("stargazers_count", 0)
        if is_selected(meta, login, args.patterns, args.forks):
            selected.append(r["full_name"])
    # Repositories that left this list (deleted, or access lost) drop out of
    # the summary, though their history stays saved.
    history.data["inventory"] = sorted(r["full_name"] for r in repos)
    archived = {r["full_name"] for r in repos if r.get("archived")}
    last_issue = {full: history.repo(full).get("lastIssue") for full in selected}
    etags = {full: history.repo(full).get("issuesEtag") for full in selected}

    def fetch_one(full):
        out = {"full": full}
        try:
            out["views"], _ = client.get("/repos/%s/traffic/views" % full)
            out["clones"], _ = client.get("/repos/%s/traffic/clones" % full)
        except (GitHubError, ValueError) as e:  # ValueError: a reply that is not JSON
            out["error"] = str(e)
            return out
        if full not in archived:  # archived: read-only, nothing new
            try:
                out["issues"], out["issuesEtag"] = read_issues(
                    client, full, last_issue.get(full), etags.get(full))
            except (GitHubError, ValueError) as e:
                if not str(e).startswith("HTTP 410"):  # 410: issues turned off
                    out["issuesError"] = str(e)
        if out["views"].get("count", 0) > 0:
            try:
                out["referrers"], _ = client.get("/repos/%s/traffic/popular/referrers" % full)
            except (GitHubError, ValueError) as e:
                out["referrerError"] = str(e)
        else:
            out["referrers"] = []
        return out

    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(fetch_one, selected))

    # GitHub caches traffic per repo, so repos can report different 14-day
    # windows. The period ends on the most common window end, so the chart
    # does not show trailing "zero" days that simply are not reported yet.
    ends, read = [], 0
    for res in results:
        full = res["full"]
        if "error" in res:
            warnings.append("%s: %s" % (full, res["error"]))
            continue
        read += 1
        h = history.repo(full)
        window = set()
        h["windows"] = {}
        for kind in ("views", "clones"):
            days_seen = set()
            for entry in res[kind].get(kind, []):
                d = day_of(entry["timestamp"])
                days_seen.add(d)
                h[kind][d] = [entry.get("count", 0), entry.get("uniques", 0)]
            if days_seen:
                h["windows"][kind] = [min(days_seen), max(days_seen)]
            window |= days_seen
        if window:
            h["window"] = [min(window), max(window)]
            ends.append(max(window))
            cov = history.data.get("coverageStart") or min(window)
            history.data["coverageStart"] = min(cov, min(window))
        h["windowUniques"] = {
            "views": res["views"].get("uniques", 0),
            "clones": res["clones"].get("uniques", 0),
        }
        merge_issues(h, res, login, full, warnings, alerts)
        if "referrerError" in res:
            warnings.append("%s referrers: %s" % (full, res["referrerError"]))
        elif valid_referrers(res.get("referrers")) is None:
            warnings.append("%s referrers: unexpected reply from GitHub" % full)
        else:
            h["referrers"] = res["referrers"]
            h["referrersFetched"] = today

    record_alerts(history, alerts)
    if selected and not read:
        raise GitHubError("Could not read traffic for any repository (%s)"
                          % results[0]["error"])
    if ends:
        counts = Counter(ends)
        history.data["latestDate"] = max(ends, key=lambda d: (counts[d], d))
    history.data["lastFetch"] = dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")
    history.data["lastSelection"] = selected


# --------------------------------------------------------------------------
# Summary
# --------------------------------------------------------------------------

def date_range(end_iso, days):
    end = dt.date.fromisoformat(end_iso)
    return [(end - dt.timedelta(days=days - 1 - i)).isoformat() for i in range(days)]


def summarize(history, args, error, warnings, alerts=()):
    data = history.data
    login = data.get("login", "")
    days = max(1, args.days)
    end = data.get("latestDate") or dt.datetime.now(dt.timezone.utc).date().isoformat()
    dates = date_range(end, days)
    prev_dates = date_range(dates[0], days + 1)[:-1]
    coverage = data.get("coverageStart") or dates[0]
    today = dt.datetime.now(dt.timezone.utc).date()
    referrers_since = (today - dt.timedelta(days=API_WINDOW_DAYS)).isoformat()
    inventory = data.get("inventory")
    # A comparison needs the previous period known for every repository in it.
    has_prev = {"views": True, "clones": True}
    star_baselines = set()

    def series(h, kind, ds, idx):
        return [h[kind].get(d, [0, 0])[idx] for d in ds]

    def stars_at(h, day):
        """(date, star count) of the latest snapshot on or before `day`."""
        snaps = sorted(k for k in h["stars"] if k <= day)
        return (snaps[-1], h["stars"][snaps[-1]]) if snaps else (None, None)

    repos_out = []
    totals = {"views": 0, "viewUniques": 0, "clones": 0, "cloneUniques": 0, "stars": 0,
              "viewsPrev": 0, "clonesPrev": 0, "starsDelta": 0}
    daily = {"views": [0] * days, "viewUniques": [0] * days,
             "clones": [0] * days, "cloneUniques": [0] * days}
    stars_known = True
    referrers = {}
    repo_referrer_days = {}

    for full, h in sorted(data["repos"].items()):
        meta = h.get("meta") or {}
        if not meta or not is_selected(meta, login, args.patterns, args.forks):
            continue
        if inventory is not None and full not in inventory:
            continue
        for key in ("views", "clones", "stars", "windowUniques"):
            h.setdefault(key, {})
        # GitHub lists every day of its window, zero days included, so a day
        # missing from the history is unknown, not zero, unless the repository
        # did not exist yet.
        created = meta.get("created", "")

        def known(kind, ds):
            return all(d in h[kind] or d < created for d in ds)

        # A change needs both periods known, for that metric.
        repo_prev = {kind: known(kind, prev_dates) and known(kind, dates) for kind in ("views", "clones")}
        for kind in has_prev:
            has_prev[kind] = has_prev[kind] and repo_prev[kind]
        v = series(h, "views", dates, 0)
        vu = series(h, "views", dates, 1)
        c = series(h, "clones", dates, 0)
        cu = series(h, "clones", dates, 1)
        for i in range(days):
            daily["views"][i] += v[i]
            daily["viewUniques"][i] += vu[i]
            daily["clones"][i] += c[i]
            daily["cloneUniques"][i] += cu[i]
        # GitHub's own 14-day unique count is exact; summing daily uniques
        # over-counts people who came back, so prefer it when windows match.
        # Otherwise the sum of daily uniques is an upper bound ("upTo"), but
        # only if every day of the period is known; if not it is "partial".
        windows = h.get("windows") or {}
        kinds, uniques = {}, {}
        for kind, daily_uniques in (("views", vu), ("clones", cu)):
            w = windows.get(kind, h.get("window"))  # one shared window in older history
            if kind in h["windowUniques"] and w == [dates[0], dates[-1]]:
                kinds[kind], uniques[kind] = "exact", h["windowUniques"][kind]
            else:
                kinds[kind] = "upTo" if known(kind, dates) else "partial"
                uniques[kind] = sum(daily_uniques)
        view_uniques, clone_uniques = uniques["views"], uniques["clones"]

        stars_now = stars_at(h, "9999-12-31")[1] or 0
        then_day, stars_then = stars_at(h, prev_dates[-1])
        stars_delta = None if stars_then is None else stars_now - stars_then
        if stars_delta is None:
            stars_known = False
        else:
            star_baselines.add(then_day)
        referrers_day = h.get("referrersFetched", "")

        repo = {
            "name": meta.get("name", full.split("/")[-1]),
            "fullName": full,
            "owner": meta.get("owner", ""),
            "url": meta.get("url", "https://github.com/" + full),
            "private": meta.get("private", False),
            "archived": meta.get("archived", False),
            "admin": meta.get("admin", False),
            "fork": meta.get("fork", False),
            "views": sum(v), "viewUniques": view_uniques,
            "clones": sum(c), "cloneUniques": clone_uniques,
            "viewUniquesKind": kinds["views"], "cloneUniquesKind": kinds["clones"],
            "viewsPrev": sum(series(h, "views", prev_dates, 0)) if repo_prev["views"] else None,
            "clonesPrev": sum(series(h, "clones", prev_dates, 0)) if repo_prev["clones"] else None,
            "dailyViews": v, "dailyClones": c,
            "stars": stars_now, "starsDelta": stars_delta,
            "referrers": valid_referrers(h.get("referrers")) or [],
        }
        repo_referrer_days[full] = referrers_day
        repos_out.append(repo)
        for key in ("views", "viewUniques", "clones", "cloneUniques", "stars", "viewsPrev", "clonesPrev"):
            totals[key] += repo[key] or 0
        totals["starsDelta"] += stars_delta or 0


    # Each reply covers the 14 days before it was fetched. Only replies from
    # the latest fetch day describe the same "last 14 days"; older ones (a
    # repository whose referrer request has failed since) are left out.
    newest = max(repo_referrer_days.values(), default="")
    for repo in repos_out:
        if not newest or repo_referrer_days[repo["fullName"]] != newest or newest < referrers_since:
            repo["referrers"] = []
        for ref in repo["referrers"]:
            agg = referrers.setdefault(ref["referrer"], {"referrer": ref["referrer"], "views": 0, "uniques": 0, "repos": []})
            agg["views"] += ref.get("count", 0)
            agg["uniques"] += ref.get("uniques", 0)
            agg["repos"].append(repo["name"])

    for kind in has_prev:
        if not has_prev[kind]:
            totals[kind + "Prev"] = None
    # One "since" date only: a total over different baseline days is not a
    # change over any single interval.
    if not stars_known or len(star_baselines) > 1:
        totals["starsDelta"] = None
    totals["starsSince"] = min(star_baselines) if totals["starsDelta"] is not None and star_baselines else None
    # Visitors are counted once per repository, so across several even exact
    # counts only add up to an upper bound.
    for key in ("viewUniquesKind", "cloneUniquesKind"):
        found = {r[key] for r in repos_out}
        totals[key] = ("partial" if "partial" in found else
                       "exact" if found == {"exact"} and len(repos_out) == 1 else "upTo")

    shown_repos = {r["fullName"] for r in repos_out}
    several_owners = len({r["owner"] for r in repos_out}) > 1
    for r in repos_out:
        r["label"] = r["fullName"] if several_owners else r["name"]

    return {
        "ok": not error,
        "error": error,
        "warnings": warnings,
        "login": login,
        "lastFetch": data.get("lastFetch", ""),
        "days": days,
        "dates": dates,
        "coverageStart": coverage,
        "totals": totals,
        "daily": daily,
        "repos": repos_out,
        "referrers": sorted(referrers.values(), key=lambda r: (-r["views"], r["referrer"])),
        "referrerWindowDays": API_WINDOW_DAYS,
        "newItems": list(alerts),
        # Announced items of the repositories shown, newest first.
        "alerts": sorted((a for a in data.get("alerts", [])
                          if isinstance(a, dict) and a.get("repo") in shown_repos),
                         key=lambda a: a.get("created", ""), reverse=True),
    }


def check_alerts(history, args):
    """Only the issue check, for the frequent alert timer: no traffic, no
    repository listing. Uses the repositories the last full refresh found."""
    data = history.data
    login, inventory = data.get("login", ""), data.get("inventory")
    if not login or inventory is None:
        return [], []  # no full refresh yet: it sets the marks
    followed = [full for full, h in sorted(data["repos"].items())
                if h.get("meta") and full in inventory and not h["meta"].get("archived")
                and is_selected(h["meta"], login, args.patterns, args.forks)]
    client = Client(get_token())

    def check(full):
        h = data["repos"][full]
        out = {}
        try:
            out["issues"], out["issuesEtag"] = read_issues(
                client, full, h.get("lastIssue"), h.get("issuesEtag"))
        except (GitHubError, ValueError) as e:
            if not str(e).startswith("HTTP 410"):
                out["issuesError"] = str(e)
        return full, out

    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(check, followed))
    warnings, alerts = [], []
    for full, res in results:
        merge_issues(data["repos"][full], res, login, full, warnings, alerts)
    record_alerts(history, alerts)
    history.save()
    return alerts, warnings


def change_repo(history, full, field, value):
    """Make a repository public/private or (un)archive it, then save its new state."""
    h = history.data["repos"].get(full)
    if not h or not h.get("meta"):
        raise GitHubError("%s is not a repository this widget knows" % full)
    if not h["meta"].get("admin"):
        raise GitHubError("You need admin rights on %s" % full)
    client = Client(get_token())
    repo, _ = client.request("PATCH", "/repos/%s" % full, {field: value})
    h["meta"]["private"] = bool(repo.get("private"))
    h["meta"]["archived"] = bool(repo.get("archived"))
    history.save()
    return {"ok": True, "error": "", "repo": full,
            "private": h["meta"]["private"], "archived": h["meta"]["archived"]}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--days", type=int, default=14)
    ap.add_argument("--repos", default="", help="comma-separated owner/repo or owner/* patterns")
    ap.add_argument("--forks", action="store_true", help="include forks matched by wildcards")
    ap.add_argument("--offline", action="store_true", help="summarize saved history only")
    ap.add_argument("--alerts-only", action="store_true",
                    help="only check for new issues and pull requests")
    ap.add_argument("--set-visibility", nargs=2, metavar=("OWNER/REPO", "public|private"))
    ap.add_argument("--set-archived", nargs=2, metavar=("OWNER/REPO", "true|false"))
    args = ap.parse_args()
    args.patterns = parse_patterns(args.repos)

    error, warnings = "", []
    try:
        history = History()
    except HistoryError as e:
        json.dump({"ok": False, "error": str(e), "warnings": [], "lastFetch": ""},
                  sys.stdout, separators=(",", ":"))
        sys.stdout.write("\n")
        return
    if args.set_visibility or args.set_archived:
        try:
            if args.set_visibility:
                full, value = args.set_visibility
                if value not in ("public", "private"):
                    raise GitHubError("Visibility must be public or private")
                out = change_repo(history, full, "private", value == "private")
            else:
                full, value = args.set_archived
                if value not in ("true", "false"):
                    raise GitHubError("Archived must be true or false")
                out = change_repo(history, full, "archived", value == "true")
        except (GitHubError, ValueError) as e:
            out = {"ok": False, "error": str(e)}
        finally:
            history.close()
        json.dump(out, sys.stdout, separators=(",", ":"))
        sys.stdout.write("\n")
        return
    if args.alerts_only:
        try:
            alerts, warns = check_alerts(history, args)
            out = {"ok": True, "error": "", "warnings": warns, "newItems": alerts}
        except (GitHubError, ValueError) as e:
            out = {"ok": False, "error": str(e), "warnings": [], "newItems": []}
        finally:
            history.close()
        json.dump(out, sys.stdout, separators=(",", ":"))
        sys.stdout.write("\n")
        return
    alerts = []
    try:
        if not args.offline:
            try:
                fetch(history, args, warnings, alerts)
                history.save()
            except GitHubError as e:
                error = str(e)
            except Exception as e:  # never leave the widget without output
                error = "%s: %s" % (type(e).__name__, e)
        summary = summarize(history, args, error, warnings, alerts)
    finally:
        history.close()
    json.dump(summary, sys.stdout, separators=(",", ":"))
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
