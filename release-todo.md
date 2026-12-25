# Before Kalon, Galene and Thyra go public

Kalon is the status bar, Galene the window manager, Thyra the launcher.

## Documentation
- [ ] Kalon: README with pictures, how to install, first steps, permissions and why each is needed
- [ ] Kalon: every setting, how to write an extension, a theme and a palette
- [ ] Galene: check the README against the running app, add pictures
- [ ] Thyra: check the README and the reference, explain prefixes and "What it shows"
- [ ] One page that shows how the three work together, and that each works alone

## Icons
- [x] Better icons for all three, made as one family
- [x] Also for Kalon Settings
- [ ] Readable at 16, 32 and 512 points, on light and dark

## GitHub
- [x] Galene: private repository
- [x] Kalon: private repository
- [x] Thyra: private repository, with the credit to raymarch by Sylvan Franklin
- [x] Kalon is under PolyForm Noncommercial 1.0.0: use and change, but not sell. Galene stays GPL-2.0-only, Thyra stays MIT
- [ ] Decide what to do with the build checks Galene took over from OmniWM. They are switched off, and on a private repository they can cost money
- [ ] Our own checks: build and tests for each change, small enough to stay free
- [ ] How work comes in: issue and pull request templates, how to contribute, how to report a security problem
- [ ] Topics, description and a picture for each repository
- [ ] Before a repository becomes public: look for private things in files and history. The commits carry a private mail address, and it becomes public with them

## Publishing
- [ ] Decide about a paid Apple Developer account. Without one, macOS warns people who download an app and asks for all permissions again after each update
- [ ] Sign and notarise the apps
- [ ] Build releases without home folder paths inside
- [ ] Version numbers, a list of changes, and one command that makes a release
- [ ] Homebrew: a tap with all three
- [ ] How people get updates
- [ ] Check that the names are free to use, also as trademarks. "Galène" is already a video conferencing server
- [ ] Try all three on a Mac that has never seen them

## Loose ends
- [ ] Final performance numbers, old against new, in the performance report
- [ ] Galene: the 411 tests that show windows, and the 43 that fail without fish, Nushell or a screen
- [ ] Galene: the format check still demands the copyright line of OmniWM in every file, so about 19 newer files fail it. Decide on one header rule before the checks run on GitHub
- [ ] Thyra: check that the panel cannot hang when an app folder is on a network drive that stopped answering
- [ ] Galene: windows all go to workspace 1 when it takes over from another window manager
- [ ] Give the repository folder its final name
