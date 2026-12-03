"""Rebuild assets/data/nba_schedule.json from ESPN's public scoreboard, one request per day.

The NBA fills in dates after the preseason release (the NBA Cup knockout window, the two
games per team left TBD until the group stage ends, postponements), so rerun this when the
schedule changes, then rebuild the app.

    python3 data_prep/fetch_nba_schedule.py [--start 2026-10-20] [--end 2027-04-11]
"""

import argparse
import datetime as dt
import json
import time
import urllib.request
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "assets/data/nba_schedule.json"
URL = "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates={}&limit=100"
# ESPN abbreviations that differ from the app's (lib/worker/espn.dart espnTeams).
ESPN = {"GS": "GSW", "NO": "NOP", "NY": "NYK", "SA": "SAS", "UTAH": "UTA", "WSH": "WAS"}


def day_games(day: dt.date) -> list[str]:
    req = urllib.request.Request(URL.format(day.strftime("%Y%m%d")), headers={"User-Agent": "rosteriq-schedule"})
    with urllib.request.urlopen(req, timeout=30) as r:
        data = json.load(r)
    teams = []
    for ev in data.get("events", []):
        if ev.get("season", {}).get("type") != 2:  # regular season only
            continue
        for c in ev["competitions"][0]["competitors"]:
            a = c["team"]["abbreviation"]
            if a == "TBD":  # NBA Cup knockout games before the bracket is set
                continue
            teams.append(ESPN.get(a, a))
    return teams


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--start", default="2026-10-20")
    ap.add_argument("--end", default="2027-04-11")
    args = ap.parse_args()
    old = json.loads(OUT.read_text())
    games: dict[str, list[str]] = {t: [] for t in old["teams"]}
    d, end = dt.date.fromisoformat(args.start), dt.date.fromisoformat(args.end)
    while d <= end:
        for t in day_games(d):
            games.setdefault(t, []).append(d.isoformat())
        d += dt.timedelta(days=1)
        time.sleep(0.3)
    unknown = set(games) - set(old["teams"])
    if unknown:
        raise SystemExit(f"unknown team abbreviations: {sorted(unknown)}")
    teams = {}
    for t, ds in sorted(games.items()):
        ds = sorted(set(ds))
        dates = [dt.date.fromisoformat(x) for x in ds]
        b2b = [x.isoformat() for p, x in zip(dates, dates[1:]) if (x - p).days == 1]
        teams[t] = {"games": ds, "backToBacks": b2b}
    out = {k: v for k, v in old.items() if k != "teams"} | {"teams": teams}
    OUT.write_text(json.dumps(out, indent=2) + "\n")
    counts = sorted({len(v["games"]) for v in teams.values()})
    print(f"wrote {OUT} · games per team: {counts}")


if __name__ == "__main__":
    main()
