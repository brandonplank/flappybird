# Making a theme

A theme changes how the game looks and sounds: sprites, buttons, icons, birds, colors, lettering and sounds. The
game's own look is a theme too, in [`Flappy Bird/theme`](Flappy%20Bird/theme), and the best place to copy from.
[`themes/midnight`](themes/midnight) is a small one, [`themes/pocket`](themes/pocket) changes nearly everything, with
its own pipes and sounds, and [`themes/holiday`](themes/holiday) has pictures of birds and a shape of its own.

## Files
A theme is a folder with a `theme.json`. Only `name` is required. Whatever is missing comes from the classic theme.

```json
{
  "format": 1,
  "name": "Neon",
  "author": "You",
  "version": "1",
  "colors": { "panelFill": "#2F2952", "text": "#FFB86B" },
  "birds": { "yellow": { "body": "#FFD166", "beak": "#FF6B6B" } },
  "sprites": { "pipe-head": "sprites/pipe-head.png" },
  "sounds": { "flap": "sounds/flap.wav" }
}
```

Paths start at the folder of `theme.json`.

## Updating
Change the files where they are. The next time someone opens the list of themes, yours says `UPDATE`, and a tap gets
the new version. The game compares `theme.json`, and asks the website whether the other files are still the same. Not
every website can tell, so raise `version` too. If the new version has a mistake in it, people keep the old one.

## Publishing
Put the folder on GitHub, in a public repo, or on any website with `https`. People open **Theme** in the settings,
choose **Add**, and type:

| Where the theme is | Address |
| --- | --- |
| In the root of a repo | `you/repo` |
| In a folder of a repo | `you/repo/folder` |
| On another branch | `https://github.com/you/repo/tree/branch/folder` |
| On a website | `https://example.com/folder` |

For several themes at one address, put a `themes.json` there. It lists their folders, which can also be full
addresses of themes somewhere else:

```json
{ "themes": ["neon", "retro", "https://github.com/someone/their-theme"] }
```

## Sprites
PNG or JPEG. Each has to have the size below, or a multiple of it for more detail, up to 4096 pixels a side. The
shape of the pipes and the bird can't change, or scores and replays wouldn't be fair. For art that isn't made of
large pixels, add `"smooth": true`.

| Size | Names |
| --- | --- |
| 288 x 512 | `day-sky`, `night-sky` |
| 336 x 112 | `land` |
| 114 x 98 | `taptap` |
| 192 x 50 | `gameover` |
| 184 x 50 | `get-ready` |
| 178 x 48 | `flappybird` |
| 130 x 50 | `paused` |
| 104 x 58 | `button-blank-large`, `icon-play`, `icon-rank` |
| 62 x 36 | `button-blank`, `icon-github`, `icon-home`, `icon-replays`, `icon-restart`, `icon-settings`, `icon-share`, `icon-stats` |
| 45 x 44 | `platinum-medal` |
| 44 x 44 | `copper-medal`, `gold-medal`, `silver-medal` |
| 32 x 14 | `new` |
| 20 x 20 | `sparkle` |
| 15 x 20 | `score-0`, `score-2`, `score-3`, `score-4`, `score-5`, `score-6`, `score-7`, `score-8`, `score-9` |
| 30 x 10 | `setting-toggle-background` |
| 14 x 20 | `back-button` |
| 16 x 16 | `button-blank-small`, `icon-close`, `icon-confirm`, `icon-dev`, `icon-load`, `icon-pause`, `icon-resume`, `icon-rewind`, `icon-send`, `icon-star`, `icon-trash` |
| 10 x 20 | `score-1` |
| 14 x 14 | `info`, `toggle` |
| 30 wide, any height up to 512 | `pipe-head`, `pipe-body`, and the same for `legacy-pipe` and `brown-pipe` (see below) |
| 34 x 24 | `bird-yellow-1`, `bird-yellow-2` and `bird-yellow-3`, and the same for the other birds (see below) |
| Square, up to 1024 | `app-icon`, for the Dock on a Mac. Other devices don't let apps use downloaded icons |

Icons go on top of `button-blank-small`, `button-blank` or `button-blank-large`, whichever has their size.
`icon-star` is white, and gets its color from `starOn` and `starOff`.

## Pipes
A pipe is put together from a head and a body. The head goes at the opening, and the body repeats from there to the
end of the pipe, so a few rows are enough. For a pattern, draw one piece of it. For a pipe without repeats, make a
body as long as the rest of the pipe. Draw both for the lower pipe, with the opening on top: the game turns them
around for the upper one.

| Names | |
| --- | --- |
| `pipe-head`, `pipe-body` | All the usual pipes |
| `legacy-pipe-head`, `legacy-pipe-body` | With Legacy Sprites switched on. Without either, the theme's usual pipes are used |
| `brown-pipe-head`, `brown-pipe-body` | The last pipe of the endgame |

Any head goes with any body, and a theme can change only one of them. They can be up to 8 times as large, for more
detail, and don't need to have the same detail. Every pipe is 30 x 512 in the game and is hit as a full rectangle, even
where the picture is see-through.

## Birds
The birds are `yellow`, `red`, `blue`, `green`, `peach`, `purple`, the rare `kup`, and `super` from 1000 points on.
There are three ways to change them:

- **Colors**, in `birds`. The parts are `outline`, `highlight`, `body`, `face`, `belly`, `throat`, `wing`,
  `wingShade`, `eye`, `eyeShade`, `pupil` and `beak`. With a `body`, the shading you leave out is worked out from it.
- **Shape**, in `birdShape`: three wing positions (up, middle, down), each with 12 rows of 17 letters, or 24 rows of
  34. Birds that players paint use it too. The letters are `O` outline, `H` highlight, `B` body, `F` face, `L` belly,
  `M` throat, `W` wing, `w` wing shade, `E` eye, `e` eye shade, `P` pupil, `K` beak and `.` for nothing.
- **Pictures**, in `sprites`: `bird-red-1` to `bird-red-3`, with the wing up, in the middle and down. All three are
  needed.

## Colors
Written as `#RRGGBB`.

| | |
| --- | --- |
| Panels and scoreboard | `panelOutline`, `panelHighlight`, `panelFill`, `panelShade`, `panelDent`, `scoreboardText` |
| Lettering | `text`, `textShadow`, `darkText`, `tagText`, `bannerText`, `bannerShadow` |
| Tooltips and chosen things | `bubbleOutline`, `bubbleFill` |
| Leaderboard tags | `tag`, `optionTag` |
| Star icon | `starOn`, `starOff`, `iconShadow` |
| On top of the game | `statusText`, `statusShadow`, `pauseOverlay`, `selection` |

## Lettering
`letters` has 5 rows of `#` and `.` for each character, up to 8 wide. Chinese, Japanese and Korean characters can't
be changed. `font` is a `.ttf` or `.otf` file for the small texts on top of the game, such as the timer.

## Sounds
`flap`, `point`, `hit`, `die` and `swoosh`, as `.wav`, `.caf`, `.mp3`, `.m4a` or `.aiff`, up to 10 seconds.

## Preview
The list of themes shows a small picture of each one. The game makes it from `day-sky`, `land`, `pipe-head`,
`pipe-body` and the yellow bird, so there is nothing to add.

## Trying it out
Add your address in the game. If something is wrong, it says which file, and what it should be. A file can have up to
10 MB, and a whole theme 50 MB. GitHub can take a few minutes to show a change.

The splash screen, system dialogs and the unfinished endgame's enemies aren't part of themes.
