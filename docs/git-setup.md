# How this repository was set up on GitHub

This page lists every step that put this project on GitHub, so you can do it all
yourself (on another machine, for another project, or again from scratch).
Run the commands in a terminal: PowerShell, or Git Bash.

## The short version

- **Git** keeps the history of every change, on your PC. **GitHub** is a copy of
  that history online (private), used as a backup and for downloads.
- One repository, three branches: `main` (tested v1), `v1-dev` (v1 work, in
  `C:\c64-port`) and `v2` (the remake, in `C:\c64-port-v2`).
- Day to day: **commit** saves a change in Git, **push** sends it to GitHub.
- A **release** is a page on GitHub with a version number (a *tag*, such as `v1.0`)
  and the game files to download. See [Making a new release](#making-a-new-release).

| What happened | When |
| --- | --- |
| Repo created on GitHub, first push of all three branches | 2026-10-27 |
| `level-viewer` renamed to `v1-dev` | 2026-10-27 |
| GitHub CLI (`gh`) logged in, releases **v1.0** and **v2.0** published | 2026-11-04 |

## What there was beforehand

- One Git repository in `C:\c64-port`, with three branches:
  - `main`: the start of the project
  - `v1-dev`: where all the v1 work was done
  - `v2`: the remake
- `v2` is checked out in a second folder, `C:\c64-port-v2`. This is a *worktree*:
  a second working folder that shares the same repository. It was made with:

  ```
  cd C:\c64-port
  git worktree add -b v2 C:\c64-port-v2
  ```

  `-b v2` creates the branch, starting from whatever was checked out at the time.
  Leave `-b` out to open a branch that already exists: `git worktree add C:\c64-port-v2 v2`.

  So v2 has its own folder and its own branch, but not its own repository:
  `C:\c64-port-v2\.git` is just a small file pointing to `C:\c64-port\.git`. On
  GitHub there is one repo, and the branch dropdown (top left) shows `v2`. This is on
  purpose: v2 is built on v1, so sharing one history lets every v1 fix go into v2
  with a single `git merge v1-dev`. It also keeps the door open for v3, one
  build that switches between both looks. Separate repos would mean copying fixes
  across by hand. Split v2 off only if it becomes a different game that no longer
  takes v1's fixes.
- A `.gitignore` that keeps the original game's files and generated files out of Git:

  ```
  dumps/
  *.d64
  *.prg
  *.crt
  *.vsf
  __pycache__/
  unpacked/
  ```

  Check it before your first push. Anything you don't want on GitHub must be in it
  before it's committed, because once something has been pushed it stays in the history.

To start a brand new project instead:

```
cd C:\my-project
git init -b main
git add .
git commit -m "First commit"
```

## 1. Create the repository on GitHub

1. Go to github.com → **+** (top right) → **New repository**.
2. Name: `hammerfist-port`. Visibility: **Private**.
3. Leave **Add a README**, **.gitignore** and **licence** all unticked, so the repo is
   created empty. If GitHub makes a first commit of its own, your first push is
   rejected because the two histories don't match.
4. **Create repository**, then copy the HTTPS address:
   `https://github.com/G0nz0uk/hammerfist-port.git`

No licence was picked on GitHub. The repo contains the original game's data, so it
stays "all rights reserved": LICENSE (added 2026-10-27) says so and that the game's
own data belongs to its owners.

## 2. Bring `main` up to date

`main` was 37 commits behind `v1-dev`. To move `main` forward without
switching branches:

```
cd C:\c64-port
git fetch . v1-dev:main
```

The `.` means "this repository". This only works if `main` can simply move forward
(a *fast-forward*), so it can't lose anything; otherwise Git refuses.

The longer way does the same thing:

```
git switch main
git merge v1-dev
git switch v1-dev
```

## 3. Write the README and commit it

Edit `README.md`, then:

```
git add README.md
git commit -m "README: what the project is, how to play, setup"
git fetch . v1-dev:main
```

The last line moves `main` up again so it has the README too.

## 4. Bring the change into v2

```
cd C:\c64-port-v2
git merge v1-dev
```

Git makes a merge commit (it opens an editor for the message; save and close it,
or add `--no-edit` to skip it).

## 5. Connect the repository to GitHub

```
cd C:\c64-port
git remote add origin https://github.com/G0nz0uk/hammerfist-port.git
git remote -v
```

`origin` is the usual name for "the copy on GitHub". Both folders see it,
because a worktree shares its repository's settings.

## 6. First push

```
git push -u origin main v1-dev v2
```

- The first time, Git Credential Manager (installed with Git for Windows) opens a
  browser window to log in to GitHub. It remembers the login afterwards.
- `-u` links each local branch to its GitHub copy. From then on, plain `git push`
  and `git pull` know where to go.

Check it worked:

```
git branch -vv
```

Each branch should show `[origin/<name>]` next to it. Then refresh the page on GitHub.

## Every day after that

| When | Command | Where |
| --- | --- | --- |
| Before starting work | `git pull` | each folder you'll use |
| After changing things | `git add .` then `git commit -m "what changed"` | the folder you worked in |
| End of the session | `git push origin main v1-dev v2` | `C:\c64-port` |
| v1 fixes into v2 | `git merge v1-dev` | `C:\c64-port-v2` |
| v1 tested and good | `git fetch . v1-dev:main` then `git push origin main` | `C:\c64-port` |
| A new branch, first push | `git push -u origin <branch>` | |

`git status` shows which branch you're on and what has changed. Run it whenever
you're unsure.

## Making a new release

A release is a version number plus the game files, on the repo's **Releases** page
(https://github.com/G0nz0uk/hammerfist-port/releases). v1 and v2 each have their own
numbers: v1 releases are `v1.0`, `v1.1`, `v1.2` … and v2 releases are `v2.0`,
`v2.1`, `v2.2` … Each new release goes up by `.1` (after `v1.9` comes `v1.10`).

### The first time only: log the GitHub CLI in

```
gh auth login
```

Choose GitHub.com, HTTPS, "Login with a web browser". `gh` is the tool that makes
releases from the terminal. It stays logged in (done 2026-11-04).

### v1 (example: v1.1)

Run in **Git Bash** (the export script is a `sh` script):

```
cd /c/c64-port
git status                       # 1. must say "nothing to commit"; commit first if not
sh tools/export.sh               # 2. builds build/Hammerfist-v1.exe and .x86_64
git push origin v1-dev           # 3. send the commits to GitHub
git tag v1.1                     # 4. name this exact commit "v1.1"
git push origin v1.1             # 5. tags are not sent by a normal push
gh release create v1.1 build/Hammerfist-v1.exe build/Hammerfist-v1.x86_64 --title "Hammerfist v1.1" --notes "What changed"
```

What each step is for:

1. A release should match a commit exactly, so there must be no uncommitted changes.
2. Godot exports the Windows and the Linux / Steam Deck builds into `build/`.
   `build/` isn't in Git (the files are too big and are made from the code anyway);
   they only go on GitHub as release downloads.
3. GitHub needs the commits before it can show a tag on them.
4. A tag is a permanent label on one commit. Unlike a branch, it never moves.
5. Tags have to be pushed by name.
6. Makes the release page from the tag and uploads both files (about 110 MB and
   80 MB, so it takes a minute). Replace "What changed" with a line or two for the
   page. `--notes-file notes.txt` takes a longer note from a file instead.

v1 is tested and released, so move `main` up to it too:

```
git fetch . v1-dev:main
git push origin main
```

### v2 (example: v2.1)

The same steps in the v2 folder. (To bring a v1 fix into v2, copy the changed files
with `git checkout v1-dev -- <file>` rather than merging. See "If something goes
wrong" below.)

```
cd /c/c64-port-v2
git status
sh tools/export.sh               # builds build/Hammerfist-v2.exe and .x86_64
git push origin v2
git tag v2.1
git push origin v2.1
gh release create v2.1 build/Hammerfist-v2.exe build/Hammerfist-v2.x86_64 --title "Hammerfist v2.1" --notes "What changed"
```

### All in one go: commit, build, push, release (example: v2.1)

When there are changes that aren't committed yet, this does everything from start to
finish. Run in **Git Bash**. Change the files, message, version and notes each time:

```
cd /c/c64-port-v2
git status                       # see what has changed
git add game/scripts/lights.gd game/scripts/game.gd game/project.godot
git commit -m "v2: what changed"
sh tools/export.sh               # builds build/Hammerfist-v2.exe and .x86_64
git push origin v2
git tag v2.1
git push origin v2.1
gh release create v2.1 build/Hammerfist-v2.exe build/Hammerfist-v2.x86_64 --title "Hammerfist v2.1" --notes "What changed"
gh release list                  # v2.1 should be at the top, marked Latest
```

1. `git add` names the files to save (`git add .` takes every changed file; check
   `git status` first so nothing unwanted goes in). If Godot has only reordered a few
   lines in `project.godot`, it's harmless and can go in too.
2. `git commit` saves them in Git on your PC.
3. `export.sh` builds the Windows and Steam Deck files from that commit.
4. Push the branch, then tag the commit and push the tag.
5. `gh release create` makes the release page and uploads both files (a minute or so).

For v1 it's the same in `/c/c64-port`, with `v1-dev`, `v1.x` and the
`Hammerfist-v1` files, then move `main` up (see the v1 section above).

### Check it worked

```
gh release list
```

Or open the Releases page. GitHub marks the newest release "Latest", whichever
version it is.

### Mistakes

- **Forgot a file, or uploaded the wrong one:**
  `gh release upload v1.1 build/Hammerfist-v1.exe --clobber` (`--clobber` replaces it).
- **Made a release by mistake:** `gh release delete v1.1`, then remove the tag too
  with `git push origin --delete v1.1` and `git tag -d v1.1`. Then start again.
- **"release not found" / the upload stopped half way:** the tag is fine. Run the
  `gh release create` line again.

## The "Compare & pull request" banners on GitHub

After you push a branch, GitHub shows a yellow banner: "*v2 had recent pushes …
Compare & pull request*". **It isn't a pull request, and nothing is waiting for you.**
It only suggests making one. It goes away by itself about an hour after the last push.
Ignore it, and don't press the green button.

A *pull request* asks to merge one branch into another on GitHub, so that someone
else can review it first. You work alone and merge on your PC
(`git merge v1-dev`, `git fetch . v1-dev:main`), so this project doesn't need pull
requests. `gh pr list` shows whether any exist; for this repo it shows none.

If a pull request does get opened by mistake: open it on the **Pull requests** tab
and press **Close pull request** (not Merge). Closing changes nothing.

## Useful commands

### Push everything at once

```
cd C:\c64-port
git push origin main v1-dev v2
```

All three branches live in the one repository, so this works from either folder.
Git only sends branches that have new commits; the rest say "Everything up-to-date".

### What is `origin`, and what does `-u` do?

- `origin` is this repository's nickname for the copy on GitHub
  (`https://github.com/G0nz0uk/hammerfist-port.git`). Any command with `origin` in it
  talks to GitHub. `git remote -v` shows the address.
- `-u` (short for `--set-upstream`) links a local branch to its GitHub copy. It's
  needed once per branch, on its first push. After that, `git status` says whether
  the branch is ahead of or behind GitHub, and plain `git push` / `git pull` know
  where to go.

### What hasn't been pushed yet?

```
git fetch
git branch -vv
```

`git fetch` asks GitHub for its latest state without changing your files. Then
`git branch -vv` shows each branch with `[origin/v1-dev: ahead 2]` and similar.
"Ahead" means commits GitHub doesn't have yet; "behind" means GitHub has commits
you don't. To list the commits themselves:

```
git log --oneline origin/v1-dev..v1-dev
```

### Why doesn't GitHub's front page show the latest changes?

The front page shows `main`, and `main` only moves when v1 has been tested
(`git fetch . v1-dev:main`, see the table above). The day-to-day work is on
`v1-dev` and `v2`: pick them in the branch dropdown (top left) to see it.

### Rename a branch (as `level-viewer` became `v1-dev`, 2026-10-27)

```
cd C:\c64-port
git branch -m level-viewer v1-dev           # rename it here
git push -u origin v1-dev                   # put the new name on GitHub, linked
git push origin --delete level-viewer       # remove the old name from GitHub
```

Then change the name wherever the docs and notes mention it. If the old name was
linked to GitHub, `git branch --unset-upstream v1-dev` drops that old link before the
push makes the new one.

### Throw away changes you haven't committed

```
git restore game/scripts/c64_sprites.gd     # one file back to its last commit
git restore .                               # every file (careful: no undo)
```

`git diff <file>` first shows what you'd be throwing away.

### Look around

| What | Command |
| --- | --- |
| Recent commits | `git log --oneline -10` |
| What a commit changed | `git show <commit>` (e.g. `git show HEAD`) |
| Which folder has which branch | `git worktree list` |
| All branches, here and on GitHub | `git branch -a` |

## If something goes wrong

- **`rejected ... (fetch first)` when pushing:** GitHub has commits you don't have
  (pushed from somewhere else). Run `git pull`, then `git push`.
- **Copying one file from v1 into v2 (e.g. this document):** don't merge, because
  v1-dev and v2 now both have their own export, splash and title changes, and
  `git merge v1-dev` conflicts on them (2026-11-04: Godot then showed v2 as "Missing
  Project", because `project.godot` had conflict markers in it). Copy just the file:

  ```
  cd C:\c64-port-v2
  git checkout v1-dev -- docs/git-setup.md
  git commit -m "docs/git-setup.md from v1-dev"
  git push origin v2
  ```

  If a merge has already gone wrong, `git merge --abort` puts everything back.
- **A merge conflict:** Git lists the files. Open each one, choose between the
  `<<<<<<<` / `=======` / `>>>>>>>` sections, delete the markers, then
  `git add <file>` and `git commit`. To give up instead: `git merge --abort`.
- **`fatal: 'v1-dev' is already checked out`:** a branch can be open in
  only one folder at a time. Work on it in the folder that has it.
- **Committed something you shouldn't have, not pushed yet:** `git reset --soft HEAD~1`
  undoes the commit and keeps your changes. If it's already pushed, ask before
  trying to remove it.
- **Login problems:** in Windows Credential Manager → Windows Credentials, remove
  `git:https://github.com` and push again to log in afresh.

## The GitHub CLI (`gh`)

`gh` lets you do the website steps from the terminal. Releases use it (see above),
but pushing doesn't. It was installed and logged in with:

```
winget install --id GitHub.cli -e
gh auth login
```

It could also have created the repo in step 1:
`gh repo create hammerfist-port --private --source C:\c64-port --remote origin`.

Handy `gh` commands: `gh release list`, `gh pr list`, `gh repo view --web` (opens
the repo in the browser), `gh auth status` (are you logged in?).
