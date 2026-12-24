# Judging the theme editor

Like the icon check, for the whole editor. Run it after any change to the
editor. It asks one thing: is it worth someone's evening?

1. Take the pictures: run the `TouchTests/testEditorTrays` screens test and
   download them.
2. `python tools/judge-editor.py OUT PICTURES` makes the judges' kit: the
   pictures, and `options.txt`, every option in plain words. Judges see only
   the kit. Never the code, the earlier grades, these notes' "Passing" part, or each other.
3. One judge for each person below. Each builds their theme on paper, step by
   step, with only the options in the kit.
4. Put the grades in `docs/dev/THEME-EDITOR-GRADES.md`, newest first, and turn
   what two or more judges stumbled on into ranked fixes.

## The three people

- **Artist.** Makes album covers and posters. Wants a theme nobody else has,
  recognisable in one glance: tries a 1970s soul record sleeve, then a cold
  brutalist poster. Leaves if everything comes out as a recolour.
- **On the fence.** Likes nice apps, has twenty minutes. Decides whether this
  editor is worth learning, or whether a ready theme will do.
- **First timer.** Never changed more than a wallpaper. Wants "cosy, like my
  room at night, with my dog on it". Doesn't know the words accent, waveform,
  chrome or tile.

## What each one hands in

- What they set out to make, each step they took (which tray, which option),
  and an honest picture in words of what came out.
- Grades from 1 to 10 with a reason: first minute, finding things, words and
  pictures on the buttons, creative reach, and wanting to come back.
- What they wanted and couldn't do. What was confusing or buried. Which
  options they would never miss.
- The one change that would raise their grades most.

## Passing

Above 8.5 on average from each of the three (owner, 23 Dec). A change to themes
or the editor that scores less, or has no grades yet, stays off or optional. The default stays simple: nobody who only
listens to music ever meets the editor.
