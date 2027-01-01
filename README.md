# FlappyBird

This is an extremely close clone to the original FlappyBird by Dong Nguyen.

## Demo
<img src="demo/demo.gif" width="200">

## Compatibility
| Platform | Minimum version | Xcode scheme |
| --- | --- | --- |
| iPhone and iPad | iOS 16 | `Flappy Bird` |
| Mac (native) | macOS 13 | `macOS` |
| Apple TV | tvOS 16 | `tvOS` |
| Apple Watch | watchOS 9 | `watchOS` |

The Apple Watch app is embedded in the iPhone app, and also runs without it.

## Controls
| | Flap / select | Move selection | Pause | Back |
| --- | --- | --- | --- | --- |
| iPhone, iPad, Apple Watch | Tap | | Pause button | Back arrow |
| Mac | Click, Space or Return (Up also flaps) | Arrow keys | P, Esc or pause button | Esc |
| Apple TV | Click the remote | Swipe or arrows | Play/Pause or Menu | Menu |
| Game controller | A (X, Y, shoulders and triggers only flap) | D-pad or left stick | Menu button or B | B |

Controllers work on everything except Apple Watch. Their Options button (View, Share or Create on some) starts
the round over straight away, and so does R on a Mac. On Apple TV, X pauses like Play/Pause on the remote.

The pause menu can resume (after a short countdown) or restart the round, go back to the home screen, or open the settings. A round
that is left early still counts toward the best score and the stats, but isn't saved as a replay.

On iPhone and iPad, hold three fingers on the home screen to switch the autopilot on or off. Holding
them during a round hands control back to you. Its scores are marked `AUTO` in the replays, and don't
count toward the best score or the stats.

With **Moving Pipes** switched on in the settings, the pipes start going up and down after a while. Rounds
that get that far are marked `MOVING` in the replays (`AUTO-M` for the autopilot) and have their own best
score.

### Birds
Tap the bird on the home screen, or **Bird** on the Look page of the settings, to choose who flies. **Random** picks
another bird each round, and is the only way to meet the rare one. **New Birds** and **Random Colors** only change
what Random picks. The `+` adds a bird of your own, up to 24, to paint part by part. During a round, a new choice
waits for the next one.

**Share** in the editor sends a bird of yours as a code, such as `407R-PWSZ-RE00-ZBXF-N431`. To add a friend's bird, use
the button next to the `+`. An Apple TV shows the code to read, and an Apple Watch can't share or add birds.

### Themes
**Theme** on the Look page of the settings changes the sprites, icons, colors, lettering and sounds. Themes come from
public GitHub repos and other websites: choose **Add** and type an address such as `name/repo`. On Apple Watch, there
are only the ones in [`themes`](themes), because there is nowhere to type. The game only contacts these places when
the list of themes is open, and then shows `UPDATE` next to themes that have a new version. [THEMES.md](THEMES.md) explains how to make one.

### Sharing
On iPhone, iPad and Mac, the share button on the game over screen sends a picture of the scoreboard, and the one
in the stats panel sends your best scores. The share button below a replay sends it as a `.flappyreplay` file.

To watch a file from someone else, open it with the game, or use Import at the bottom of the replay list. It is
marked `FRIEND` and never counts toward your scores or stats. Both of you need a version of the game with sharing.

### Verified scores
A check mark next to a score means that the game flew the round again, from its seed and flaps, and it is real:
the bird fits through every pipe, matches the recording, and has the right seal, a chain of checksums with one
link per pipe. Replays from others are checked when you import them, and edited ones are refused.

Without a check mark, a score isn't necessarily fake. Only rounds played since this was added can be
checked, in builds with the same score key. Autopilot rounds are never verified.

This makes cheating hard, not impossible. A key can be dug out of an app, and a program can play a real round.

### Challenge settings
The settings have four pages: General, Look, Gameplay and Challenge. The last one is for harder, easier and
faster rounds:

| Setting | Choices |
| --- | --- |
| Game speed | 0.75x to 2x |
| Speed up | 5% faster every 10 points, up to 2.5x |
| Pipe gap | Narrow, normal or wide |
| Pipe spacing | Close, normal or far, which is like version 1.3 of the original game |
| Timer | Shows how long the round has taken |
| Quick restart | Goes straight to the next round after a crash |

Every combination of the first four has its own best score. The stats panel shows the best scores with all of
them at normal. Changes during a round wait for the next one, and replays keep what they were played with.

### The endgame
**Work in progress.** It is off unless switched on in the developer menu, so release builds don't have it. Its enemies are plain boxes for now.

It follows the legend of level 999. From 918 on, the pipes form a maze, and then come alive:

| | |
| --- | --- |
| The Maze | Tight steps |
| The Teeth | Rows that lean toward the bird from above and below |
| It's Alive | Upright pipes, each going up and down on its own |
| Crushers | Slam shut again and again, also right behind the bird |
| Sliders | Move toward the bird and away from it |
| Scissors | The upper half goes one way and the lower half the other |
| The Jaws | The leaning rows again, moving up and down as one |
| Mayhem | Two of these at once |
| Pipe enemies | Come out of the pipes, and the later pipes move too |
| Final boss | Throws projectiles from the brown pipe at 999. When it hides, the pipe lunges and slams three times. Then fly through it to reach 1000 |

The slams are timed so that a pipe is always open when the bird gets there. Any change to `Endgame.swift` breaks
earlier replays of the endgame.

### Developer menu
Debug builds have a `DEV` button in the top right corner. It opens a menu with the autopilot, invincibility,
pipes that move from the start, the endgame, starting at 910 or 995 to try it right away, a fixed level
seed, hitboxes and a frame rate counter. Tapping it during a round pauses first. The choices last until the
app closes. Rounds played with invincibility, early moving pipes, the endgame, a later start or a fixed seed
don't count toward the best score or the stats.

## Languages
The game follows the device's language: English, Spanish, French, German, Portuguese, Italian, Russian, Japanese,
Korean, and Simplified and Traditional Chinese. Anything else gets English. The title pictures, the developer menu
and the unfinished endgame are only in English.

The texts are in `Flappy Bird/Localizable.xcstrings`, which Xcode can edit. A line break in a label starts a new
line in the menu. After changing Japanese, Korean or Chinese, run `scripts/make-pixel-glyphs.py`, which adds the
characters the new text needs. It explains where to get the font.

## Installation
The '.ipa' and '.dmg' for FlappyBird can be found on the [release page](https://github.com/brandonplank/flappybird/releases).

Except on Apple Watch, the game asks GitHub once a day whether there is a newer release, and tells you on the home
screen. You can be reminded in 3 days, skip that version, or turn it off for good. **Update Notices** in the settings
turns it off and on. For this, the tag of a release has to be its version, such as `0.4.10`. Drafts and pre-releases
don't count.

## Changing the version
Edit `Version.xcconfig`. Every app reads its version and build number from there.

## Packaging a release
```
scripts/package.sh
```

This makes the Mac `.dmg` and unsigned `.ipa` files for iPhone, Apple TV and Apple Watch in `dist`,
named after the version in `Version.xcconfig`. The iPhone app comes both with the Apple Watch app
inside and without it (`no-watch`). There are also zips of the debug symbols that make crash reports
readable. Add `mac`, `ios`, `tvos` or `watchos` to make only those, or `--help` for the other options.

## Publishing to AltStore, Sileo and Zebra
`scripts/update-repos.py` makes a small website in `site`, for `https://repo.brandonplank.org`. People add:

| App | Address |
| --- | --- |
| AltStore and SideStore | `https://repo.brandonplank.org/apps.json` |
| Sileo and Zebra | `https://repo.brandonplank.org/` |

The downloads and release notes come from the GitHub release. For a new version:

1. Run `scripts/update-repos.py --build`. It makes the `.ipa` files and two `.deb` packages in `dist`.
2. Attach them to a GitHub release with the version as its tag, such as `0.4.7`. Keep the file names.
3. Run `scripts/update-repos.py` again, and upload the contents of `site`.

Files that aren't on GitHub are put in `site` instead, so the downloads work without steps 2 and 3 too.
Don't replace files in a release later: the checksums would no longer match, and they wouldn't install.

The folder isn't in git and remembers the earlier versions, so keep a copy, or download the live one before
an update. The script needs `brew install dpkg ldid`.

## Crash reports
Official builds send crash reports to Sentry, except on Apple Watch, where Sentry can't detect crashes.
Builds you make yourself send nothing. To send reports to your own Sentry project, create
`Local.xcconfig` (ignored by git) next to `Version.xcconfig`, with your DSN:

```
SENTRY_DSN = https:/$()/key@example.ingest.sentry.io/project
```

The `$()` is needed because `//` starts a comment in these files.

## Score key
Scores are sealed with a secret key, `SCORE_KEY` in the same `Local.xcconfig`. Any long random text works, such as
the output of `openssl rand -hex 32`. Builds without one only verify scores from other builds without one. Keep a
copy: with a new key, earlier scores lose their check marks.

## Leaderboard
The podium button opens the leaderboard. On Apple Watch, it's in the settings. You can look without joining. Once you
join with a name, each round is played on a level from the server and sent there when it ends. If there's no connection
at that moment, the score is sent later. A round that starts without a connection only counts on your device. Each
score has tags that show the physics and difficulty it was played with, and the filters leave only some of them. Tap a
score to watch its replay, or your name to change it or delete your player.

To be the same player on several devices, tap your name and **Add Device** on the first one. It shows a code of 8
digits, which works once, for 10 minutes. On the other one, tap **Join** (or your name) and **Enter Code**. If that
device already had a player, its scores move along. **Sign Out** leaves the player to the other devices. Only the
leaderboard is shared: statistics, replays and the best score on the device stay there.

To play without the leaderboard, turn off **Online Play** in the settings. That hides the button, and the game no longer contacts the
server. It doesn't delete your player. Do that on the leaderboard first, if you want to.

The button is only there in builds that have the address of a server and a [score key](#score-key), in
`Local.xcconfig`:

```
LEADERBOARD_URL = https:/$()/scores.example.com
```

[`server`](server) is that server, in Rust. It flies every round again, and has filters, bans, and a panel for
moderators. Its README explains how to run it. If you change how the bird flies or the pipes move, change
`server/src/game.rs` too, or it will refuse real scores.

## License
- [MIT](https://choosealicense.com/licenses/mit/)
- The Japanese, Korean and Chinese characters come from [Fusion Pixel Font](https://github.com/TakWolf/fusion-pixel-font),
  under the [SIL Open Font License](Flappy%20Bird/fonts/FusionPixel-OFL.txt)
- Copyright (c) 2019 - 2022 Brandon Plank, ThatcherDev (The FlappyBird Revision Team)

## Notice
We do not own most of the Flappy Bird assets, or the Flappy Bird name, some of the assets
were extracted straight from the game. They are the work and copyright of original 
creator Dong Nguyen and .GEARS games (http://www.dotgears.com/).

I took this Tweet (https://twitter.com/dongatory/status/431060041009856512 /
http://i.imgur.com/AcyWyqf.png) by Dong Nguyen, the creator of the game, as an open 
invitation to reuse the game concept and assets in an open source project. 
There is no intention to steal the game, or claim the Flappy Bird name as my own.

If the copyright holder would like for the assets to be removed, please open an 
issue to start the conversation.
