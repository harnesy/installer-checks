# Installer checks

These checks install [harnsy](https://harnsy.dev) from its packages on a clean
Mac or Windows computer, update it, break it on purpose and repair it, go back
to the version before, and remove it. After each step they look that harnsy
works and that nobody's files are lost.

They run by hand on GitHub's own machines: Macs with Apple and Intel chips,
Windows on Intel/AMD and on ARM.

A version that is not released yet is checked too. Its packages come here
encrypted and the full report leaves encrypted; the public log says PASS or
FAIL for each step.

- `mac/check.sh` — the macOS package, step by step
- `mac/pages.sh` — pictures of its pages, light and dark
- `windows/check.ps1` — the Windows setup file, step by step
- `e2e` — harnsy's own scenarios on a Mac; the public log says PASS or FAIL by
  number
- `film` — the installation by the mouse, recorded; the recording is encrypted

harnsy itself: <https://github.com/harnesy/app>.
