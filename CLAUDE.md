# Fantasy Analyzer (RosterIQ)

Flutter iPhone app for two NBA fantasy leagues (9-cat H2H):
- **Jerusalem League** (Yahoo, league 1623): my team is "Ironi shaide" (team id 1). Stored as `league` in `snapshot.json`.
- **Fantrax League** (`leagues[0]`, id nqdv8epumt8jbcgt): my team is "Shaide" ("My Team" in the snapshot).

Data lives in `snapshot.json` on the `data` branch, which GitHub jobs force-push. Always clone it fresh, never edit an old copy.

Never make roster moves (adds, drops, lineups, trades) in Yahoo or Fantrax. The user does those.

## Command: "sync"
"sync" means **sync both leagues**, in this order:

1. **Yahoo, through the user's Chrome (Claude in Chrome).**
   - Never use cookie scraping or a headless login.
   - Open a tab on `https://basketball.fantasysports.yahoo.com/nba/1623`. It's already logged in.
   - Run one in-page `javascript_tool` script. The latest copy is `syncNN.js` in the session scratchpad, or rebuild it from the parsers in `lib/worker/yahoo.dart`. The script:
     - Sets `window.__prev` to the last published rosters.
     - Fetches the 12 team pages (`/nba/1623/1..12`) and the current week's 6 matchup links from the league page, with 4–8 s between requests.
     - Fetches daily lineups (`/nba/1623/<id>?date=YYYY-MM-DD`) for team 1 and my current opponent, for each day of the week so far.
     - Builds `{fetchedAt, teams, matchups, lineups, weekEnds}`.
     - Reports length, checksum `h=(h*31+byte)%1000000007`, roster changes against `__prev`, and any `fgPct==0` with `fga>0`.
   - Strip commas from numbers ("1,059").
   - On the Monday after a week ends, also re-fetch last week's 6 matchups (`matchup?week=N&mid1=&mid2=`) with `remaining=0`.
   - Read `window.__r` back in ~700-char slices. Rebuild yahoo.json in Python with `json.dumps(ensure_ascii=False, separators=(',',':'))` and check that length and checksum match the browser's.
   - Publish: commit yahoo.json as an orphan commit and force-push it to the `yahoo` branch. The scratchpad repo has no remote, so push to `$(git remote get-url origin)`.
2. `gh workflow run scrape.yml` → wait until it finishes (`gh run watch`).
3. `gh workflow run fantrax.yml` → wait. Everything comes from Fantrax's logged-in API (fxpa) with the cookie stored via the bot's `/fantrax_cookie`: the calendar from live scoring, rosters and daily lineups (active / BN / IL) from `getTeamRosterInfo`. The public fxea API has needed an API key since 2026-12-16. If the job says the cookie expired, ask the user to send a fresh one. It shares the `data-branch` concurrency group with scrape.yml, so run them one after the other. `gh run list -L 1` right after dispatching can return the previous run: wait ~15 s or check the start time.
4. Verify in the fresh `data` branch `snapshot.json`: `league.yahooSyncedAt` equals the new fetchedAt, and `leagues[0].fantraxSyncedAt` is fresh. Report any roster changes.

## Command: "analyze"
"analyze" means **analyze this week's matchup in both leagues** (sync first if the data is more than a few hours old):
- Start from the current week's totals so far. Yahoo gives FGM/FGA, FTM/FTA and games remaining; Fantrax gives no attempts, so estimate them from PTS and the percentages.
- Project the rest of the week:
  - Use each player's per-game season averages (`players` in the snapshot).
  - Use the NBA schedule in `assets/data/nba_schedule.json` (refresh it with `data_prep/fetch_nba_schedule.py` if it's stale).
  - Discount for injuries (`injuries`: Out → 0 until `returnDate`, otherwise 0.75).
  - Each day, count the top 10 starters by `totalZ`. Yahoo and Fantrax both start 10.
- Win probability per category: a normal approximation for counting stats (variance ≈ 1.3 × the projected rest-of-week totals; TO is reversed). For FG% and FT%, use binomial variance on the remaining attempts.
- Report:
  - Per category: my projected total vs. the opponent's and my win %.
  - Expected categories won, and P(≥5) / P(≥6) via Poisson-binomial.
  - Full days (more than 10 players playing): who to sit.
  - Actionable moves: streamers who add games on light days, and which categories they swing.
- **Full days:** always count how many of my players play each remaining day (both leagues start 10). A day with 10 or more is full, so a pickup's game that day is worth nothing. For every pickup, list only its usable days (days with under 10 playing, after any other moves), say which days are full, and never sell a game on a full day as a gain.
- **Positions and slots:** always check them before suggesting moves.
  - Both leagues start 10: PG, SG, G, SF, PF, F, C and 3 Util. Each day's starters must fit those slots by eligibility, not just the top 10 by `totalZ`.
  - Read each of my players' current slot (active / BN / IL) from the latest lineup: `yahoo.json` lineups for Yahoo, `leagues[0].lineups` for Fantrax.
  - For Fantrax position eligibility, use Fantrax's own (`posShortNames` from `getTeamRosterInfo`; `fantrax.yml` with `dump=true` saves it). It differs from ESPN's. For players not on my roster, ESPN's positions are the fallback; say so.
  - Players on IL don't take a roster spot. Never suggest dropping an IL player to make room. A pickup needs a non-IL drop, unless a bench spot is open, or an IL slot is open and an injured player can move there.
  - With every move, say which slot the pickup fills and on which days.
- **Free agents:** decide who is available by player ID, never by name text. Yahoo abbreviates names ("N. Alexander-Walker"); resolve every rostered name to an ID first and stop if any name doesn't resolve.
- Answer in English unless the user writes in Hebrew.

## Command: "go"
"go" means **"sync" and then "analyze"**, both leagues, with no questions in between:
- Run every "sync" step, then "analyze" on the fresh data.
- If one part of the sync fails (e.g. the Chrome extension is disconnected, or the Fantrax cookie expired), still sync the other league and analyze it. Analyze the failed league on its last data and say how old that data is.
- Only count days still to be played: today's games count, and finished days are already in the totals.
- End with one short summary per league: win odds now, and the best move with its usable days.

## Install on the phone
Install only to device `00008150-00050C3A3CF8401C`, never "Shir's iPhone".
- Build: `flutter build ios --release --dart-define-from-file=secrets.json`
- Install: `xcrun devicectl device install app --device 00008150-00050C3A3CF8401C build/ios/iphoneos/Runner.app`
- Free signing expires after 7 days. The phone must be unlocked and on the Mac's Wi-Fi.
