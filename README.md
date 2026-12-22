# Mako

Press ⌥Space or click the menu bar icon, type what you want in English or Taglish, and Mako opens the file or app. It can also fix grammar, change tone, summarize and list to-dos. It runs on Apple's on-device model.

App names show up as you type, so "brave" and Return is enough. Small typos get a suggestion.

One clear match opens right away. Otherwise you get the top 3: pick with the arrow keys and Return, or click. Esc closes. Right-click the icon to quit.

## Fix grammar and summarize

Highlight text in any app, press ⌥Space, then pick Fix grammar, Change tone, Summarize or List to-dos. Or press ⌥⇧Space to fix it straight away. Return replaces the highlighted text; nothing changes before that.

This needs the Accessibility permission. Without it, copy the text (or a PDF, Word or text file in Finder) first, then type "fix my grammar", "make this more polite", "summarize this" or "pull out the to-dos". Short text can go straight in: "fix this: she dont like it".

Changed words are underlined. If a fix changed a lot, Mako offers Copy instead of Replace.

## Run it

Needs macOS 26, Apple Intelligence turned on, and Apple's command line tools.

```bash
./build.sh --install
```

This puts Mako in Applications and makes it start at login. Right-click the menu bar icon to turn that off.

Builds are signed with a "Mako Local Signing" certificate from your login keychain, so macOS remembers the Accessibility permission between builds. On a Mac without that certificate, Mako still builds, but you have to allow it again each time: remove it with the minus button in System Settings > Privacy & Security > Accessibility, then choose Allow Highlighted Text from the menu bar icon.

## Check it

```bash
build/Mako.app/Contents/MacOS/Mako --check                      # dates, ranking, app names
build/Mako.app/Contents/MacOS/Mako --eval evals/commands.tsv    # does the model pick the right action?
build/Mako.app/Contents/MacOS/Mako --eval-writing evals/grammar.tsv   # grammar fixes, and a long summary
build/Mako.app/Contents/MacOS/Mako --eval-tone evals/tone.tsv
build/Mako.app/Contents/MacOS/Mako --eval-todos evals/todos.tsv
build/Mako.app/Contents/MacOS/Mako --summarize report.pdf
build/Mako.app/Contents/MacOS/Mako --try "buksan yung file kahapon"   # show the result, open nothing
```

`--ui-check <folder>` tests the popup itself. Quit Mako first, and don't type while it runs.

## Look

Blue shark above, black water below: you type on the blue and results surface on the black. The fin follows your typing and patrols while the model thinks. It holds still if Reduce Motion is on. Everything is drawn in code in `Sources/Mako/Shark.swift`, including the app icon.

## What it remembers

How often you open each file and app through Mako, so your usual ones come first. It stays on this Mac. Clear it with Forget What I Open in the menu.

## Limits

- Searches file names and dates in your home folder, not what's inside files.
- Never shows files that would run something, such as installers and scripts ending in `.command`.
- Check fixes before you use them. The model misses some mistakes and sometimes swaps a word, more often in Taglish.
- Text that is mostly Tagalog may be refused, because Apple's model doesn't support it.
- Changing the tone of Taglish works less often than English. Mako warns you if Tagalog or a number got lost.
- To-dos can miss a task or its owner. They copy as `- [ ]` checkboxes for Obsidian, Notion and GitHub.
- Summaries are in English. They can mix up who did what.
- Can't read scanned PDFs or PowerPoint files.
