# Copy audit

Rules applied to tool names, tool descriptions, home, search, sidebar, empty and drop states, progress and result and error text, permission banners, menus, About strings in Info.plist, and the README.

1. No named feelings or stock comfort ("Oops", "Done! Enjoy", "Great"). Say what happened.
2. No hedges: might, could potentially, may, in many cases, simply, just, easily.
3. No weightless nouns: experience, solution, seamless, powerful, robust, insights, unlock, streamline, effortless, elevate.
4. No invented round counts. The catalog has 102 tools.
5. No stock phrases: at your fingertips, all in one place, Swiss Army knife, get started, drag and drop to begin.
6. README only: mixed sentence length, uneven paragraphs, no em dash, no closing summary, no cadence triplet.

Buttons keep ordinary verbs: Open, Save, Retry, Cancel, Open System Settings.

## Counts

`ci/check_copy.py` scanned 922 strings (102 tool names, 102 summaries, category titles and taglines, permission names and reasons, Info.plist usage strings, SwiftUI labels and errors, and the README). Hits after the edit: 0.

`CatalogTests.testUserFacingCopyAvoidsBannedWords` scans the same catalog, tagline, and permission corpus and fails on the banned list, `!`, or emoji.

Strings changed: 22, plus the README.

## Before -> after

| Before | After |
|---|---|
| What do you want to finish? | 102 tools on this Mac. |
| Video, sound, pictures, documents, and the small chores that pile up. The files stay here. | Video, sound, pictures, documents, and file chores on this Mac. Nothing leaves the machine. |
| Tools you open will line up here. | Opened tools are listed in this row. |
| Beautify Screenshot | Frame Screenshot |
| Change a video’s pixel size, keeping the shape if you want. | Set a pixel width and height. Keeps the aspect ratio. |
| Stamp text onto pictures so copies are easy to recognize. | Stamp text onto the picture. Saves name-marked.ext in the same folder. |
| Turn Markdown into a PDF you can read and share. | Turn a Markdown file into a PDF. |
| Count words, characters, lines, and a rough reading time. | Count words, characters, and lines. Reading time uses 200 words a minute. |
| Preview a sort of Downloads into folders by kind, then move the files. | Group Downloads by kind, then move the files. |
| See what is filling the disk, including common space hogs, and trash what you choose. | Measure caches, backups, logs, and Downloads, then trash what you choose. |
| Scan common space hogs | Scan large home folders |
| Transcribe, translate, and reshape text | Transcribe, translate, count, and edit text |
| Rename, zip, and sort what you keep | Rename, zip, and sort files on disk |
| Free up space and fix everyday snags | Disk space, login items, and displays |
| Format, decode, and generate without leaving the Mac | Format, decode, hash, and generate values |
| Satchel needs … permission so {tool} can finish. | Satchel needs … permission for {tool}. |
| Coming soon | Not built yet |
| This tool is listed so you can find it, but it is not built in this version. Nothing is uploaded, and nothing is changed on disk. | This tool is in the catalog. It is not built in this version. It does not upload files or write to disk. |
| No internal battery was found. Desktop Macs often have none. | No internal battery was found. |
| No speech was recognized. On-device recognition may need a language download in System Settings. | No speech was recognized. Download the language in System Settings > Keyboard > Dictation, then try again. |
| Type something to speak. | No text to speak. |
| Reading value "—" when the count is zero | 0 min |

The README lost its em dash. The opening states the tool count. The last line says the snapshot render is offscreen.

## Left as written

- Done, Open, Save, Retry, Cancel, and Open System Settings are the control verbs.
- "Drop files, or click to choose" is the drop control. It is not the phrase "drag and drop to begin".
- "Could not read that Word file" and the same pattern elsewhere use "could not" as the failure. The banned hedge is "could potentially".
- "Save an unlocked copy" describes a PDF with the password removed. The search keyword `unlock` is not shown as a sentence.
- The password generator's symbol alphabet in `DevCodecs.swift` includes `!`. That string is the character set, not a sentence. The control is labeled "Symbols".
- The tool id `beautify-screenshot` stays, so snapshot file names do not move. The visible name is Frame Screenshot.
- "Leave the end empty to keep the rest of the file" states the empty-field behavior of Trim.
