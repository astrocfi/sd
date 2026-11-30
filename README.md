# Introduction

Sd is a square dance caller's helper.  The program assists you in
writing sequences
for Western square dancing by doing the checker pushing.  You tell the
program what call you want to call next, and it computes the resulting
setup and shows it to you.

## Downloading Sdtty

Each release on the
[Releases page](https://github.com/astrocfi/sd/releases) has a ready-to-run
Sdtty for x86-64 Linux, `sd-<version>-linux-x86_64.tar.gz`. It doesn't need any
libraries. Unpack it and run Sdtty from its directory, giving the level:

```bash
tar xzf sd-39.87-linux-x86_64.tar.gz
cd sd-39.87-linux-x86_64
./sdtty c4
```

Sdtty reads its call database, `sd_calls.dat`, from the current directory; to
run it from elsewhere, give the database with `-db`. The manuals are in the
archive's `doc` directory. `SHA256SUMS`, beside the archives, holds their
checksums.
