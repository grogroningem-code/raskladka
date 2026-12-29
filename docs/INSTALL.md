# Raskladka: install guide

Raskladka fixes words typed in the wrong keyboard layout, for English and Russian:
`ghbdtn` becomes `привет` when you press Space. It lives in the menu bar (`EN` / `RU`).

You need macOS 14 (Sonoma) or later, on Apple silicon or Intel, and both an English and a
Russian layout enabled in System Settings → Keyboard → Text Input → Input Sources.

## 1. Install

1. Open `Raskladka-<version>.dmg`.
2. Drag **Raskladka** onto **Applications**.
3. Eject the disk image.

## 2. First launch

Open Raskladka from Applications.

If macOS says it **can't verify the developer** or that the app "can't be opened" (this build may
not be notarized by Apple):

1. Click **Done** (not Move to Bin).
2. Open **System Settings → Privacy & Security**, scroll to *Security*, and click **Open Anyway**
   next to the line about Raskladka. Confirm with your password.
3. Open Raskladka again and click **Open**.

You only do this once per version.

## 3. Allow Accessibility

Raskladka needs to see and retype keystrokes, so macOS asks for **Accessibility** access:

1. Click **Open System Settings** in the prompt (or go to System Settings → Privacy & Security → Accessibility).
2. Turn on **Raskladka**.

The menu-bar icon changes from ⚠︎ to `EN` or `RU` within a few seconds. Try it: type `ghbdtn` and
press Space; you should get `привет`.

If it stays ⚠︎, see **If it doesn't react to typing** below.

**Using Punto Switcher or another layout switcher?** Quit it, or both will fix the same word.

## 4. Use it

- **It fixes words by itself** when you press Space or Return, and often sooner: once the first letters can't
  start a word in this layout (`ghb` → `при`), it switches in the middle of the word and you keep typing.
  You can turn that off in the menu (**Switch in the middle of a word**).
- Names after `@` and channels after `#` are left alone.
- **Tap Right ⌥ Option** (on its own) to convert the word you're typing or the one you just typed.
  Tap again to flip back. Double-Shift can be chosen instead in the menu.
- **Didn't want a fix?** Tap Right ⌥ Option to put it back, or delete the word and type it again the way you
  had it. Backspace just deletes (there's a menu option to make Backspace right after a fix undo it).
- Punctuation is converted by key too: in Russian – PC `?` is Shift+7, so `ltkf&` becomes `дела?`.
- If you put back the same word twice (with Right ⌥ Option, or by deleting and retyping it), Raskladka offers to **never switch it**: the exact word,
  or words starting with, ending with or containing some letters.
- If it leaves a word alone and you switch it yourself twice (with Right ⌥ Option, or by erasing it and
  retyping it in the other layout), it offers to **always switch it**, single letters like `z` → `я` included.
- Manage both in the menu under **Word rules**.
- In the menu: turn automatic switching off, turn it off for the app you're in (terminals are off by
  default), and **Open at login**.

## Updating

1. Quit Raskladka from its menu.
2. Drag the new version into Applications and choose **Replace**.
3. Open it. If macOS blocks it, do **Open Anyway** again (step 2 above).
4. **Allow Accessibility again**, the way described below. macOS treats each new version as a
   new app, so the old permission no longer applies, even though Raskladka still looks ticked.

## If it doesn't react to typing

The menu bar shows ⚠︎, or words aren't converted, while Raskladka is ticked in Accessibility. The
tick belongs to an older copy. **Switching it off and on does not help**; remove it instead:

1. System Settings → Privacy & Security → **Accessibility**.
2. Select **Raskladka** and click **–** below the list (confirm with your password).
3. Quit Raskladka from its menu and open it again.
4. Allow it in the prompt that appears, or click **+** in the Accessibility list and add it from
   Applications.
5. If macOS also asks about **Input Monitoring**, allow that too.

Within a few seconds the menu bar shows `EN` or `RU`. Raskladka also explains this itself in a
message a few seconds after launch when it can't see your typing.

## Removing

Quit it from the menu, delete it from Applications, and remove it from the Accessibility list.
Settings are in `~/Library/Preferences/local.raskladka.plist`.

## Privacy

Raskladka runs entirely on your Mac. In memory, until you quit it, it keeps the last few words typed
and the beginnings of words it has looked up in the dictionary. On disk it saves only its settings and your word
rules. It never logs what you type, and it makes no network connections. It never sees password fields.
