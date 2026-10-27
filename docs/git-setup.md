# How this repository was set up on GitHub

This page lists every step that put this project on GitHub, so you can do it all
yourself (on another machine, for another project, or again from scratch).
Run the commands in a terminal: PowerShell, or Git Bash.

## What there was beforehand

- One Git repository in `C:\c64-port`, with three branches:
  - `main`: the start of the project
  - `level-viewer`: where all the v1 work was done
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
  with a single `git merge level-viewer`. It also keeps the door open for v3, one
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

`main` was 37 commits behind `level-viewer`. To move `main` forward without
switching branches:

```
cd C:\c64-port
git fetch . level-viewer:main
```

The `.` means "this repository". This only works if `main` can simply move forward
(a *fast-forward*), so it can't lose anything; otherwise Git refuses.

The longer way does the same thing:

```
git switch main
git merge level-viewer
git switch level-viewer
```

## 3. Write the README and commit it

Edit `README.md`, then:

```
git add README.md
git commit -m "README: what the project is, how to play, setup"
git fetch . level-viewer:main
```

The last line moves `main` up again so it has the README too.

## 4. Bring the change into v2

```
cd C:\c64-port-v2
git merge level-viewer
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
git push -u origin main level-viewer v2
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
| End of the session | `git push` | each folder you committed in |
| v1 fixes into v2 | `git merge level-viewer` | `C:\c64-port-v2` |
| v1 tested and good | `git fetch . level-viewer:main` then `git push origin main` | `C:\c64-port` |
| A new branch, first push | `git push -u origin <branch>` | |

`git status` shows which branch you're on and what has changed. Run it whenever
you're unsure.

## If something goes wrong

- **`rejected ... (fetch first)` when pushing:** GitHub has commits you don't have
  (pushed from somewhere else). Run `git pull`, then `git push`.
- **A merge conflict:** Git lists the files. Open each one, choose between the
  `<<<<<<<` / `=======` / `>>>>>>>` sections, delete the markers, then
  `git add <file>` and `git commit`. To give up instead: `git merge --abort`.
- **`fatal: 'level-viewer' is already checked out`:** a branch can be open in
  only one folder at a time. Work on it in the folder that has it.
- **Committed something you shouldn't have, not pushed yet:** `git reset --soft HEAD~1`
  undoes the commit and keeps your changes. If it's already pushed, ask before
  trying to remove it.
- **Login problems:** in Windows Credential Manager → Windows Credentials, remove
  `git:https://github.com` and push again to log in afresh.

## Optional: the GitHub CLI

`gh` lets you do the website steps from the terminal. It isn't needed for the above.

```
winget install --id GitHub.cli -e
gh auth login
gh repo create hammerfist-port --private --source C:\c64-port --remote origin
```
