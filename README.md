# Introduction

Sd is a square dance caller's helper.  The program assists you in
writing sequences
for Western square dancing by doing the checker pushing.  You tell the
program what call you want to call next, and it computes the resulting
setup and shows it to you.

## Downloading Sdtty

Each release on the
[Releases page](https://github.com/astrocfi/sd/releases) has a ready-to-run
Sdtty for two systems:

- **Linux** (x86-64): `sd-<version>-linux-x86_64.tar.gz`. It doesn't need any
  libraries.
- **macOS** 11 or later, on Apple silicon or Intel:
  `sd-<version>-macos-universal.tar.gz`.

Unpack the archive and run Sdtty from its directory, giving the level:

```bash
tar xzf sd-39.87-linux-x86_64.tar.gz
cd sd-39.87-linux-x86_64
./sdtty c4
```

Sdtty reads its call database, `sd_calls.dat`, from the current directory; to
run it from elsewhere, give the database with `-db`. The manuals are in the
archive's `doc` directory. `SHA256SUMS`, beside the archives, holds their
checksums.

The Mac Sdtty isn't signed by Apple. If you download it with a web browser,
macOS refuses to open it, saying that it can't verify the program or its
developer. To allow it, run this in Sdtty's directory, then start it again:

```bash
xattr -d com.apple.quarantine sdtty
```
