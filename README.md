# spg: master password, in bash

Using the same password for multiple accounts is very **unsafe**. If one of
those sites gets compromised, every account that shares the password is
exposed, which can lead to identity theft.

The idea is to memorise one reasonably long, secure **master password** and
derive a distinct, non-dictionary password for each site from it. Nothing is
stored and nothing leaves your machine.

This is the command-line version of [pass.luc.sh](https://pass.luc.sh)
([source](https://github.com/lucsh/master-password)) and produces the same
passwords for the same inputs.

## Usage

```sh
./spg.sh -s admin@service-environment
```

You are prompted for the master password (input is hidden), and the result
goes to your clipboard (`pbcopy`, `wl-copy`, `xclip`, `xsel` or `clip.exe`).
If no clipboard is available, the password is printed highlighted
white-on-white: select it to read it.

| Option | Meaning |
| --- | --- |
| `-s, --seed SEED` | seed, e.g. `admin@service-environment` |
| `-p, --pass PASS` | master password (avoid: it ends up in shell history and `ps`) |
| `-l, --length N` | length, 1–64 (default 15) |
| `-c, --no-caps` | no uppercase section |
| `-e, --no-symbols` | no symbols |
| `-o, --stdout` | print the password instead of copying it |
| `-z, --header` | show the banner |
| `-h, --help` | help |

Requirements: bash 3.2+ (the macOS default works), `iconv`, and one of
`sha256sum`, `shasum` or `openssl`.

## Tests

```sh
tests/compat.sh   # requires jq
```

`tests/password-fixtures.json` is a verbatim copy of the website's
compatibility fixtures. The algorithm deliberately reproduces the website's
legacy quirks, so never change expected values to make a test pass: any
algorithm change has to be versioned on the website first.

## Deployment

The "Bash version" link on pass.luc.sh downloads
[luc.sh/files/spg.sh](https://luc.sh/files/spg.sh). That file lives only on
the server, outside both sites' builds, so publish it from here after merging:

```sh
scripts/deploy.sh            # dry run: tests, then compare with the live file
scripts/deploy.sh --deploy   # publish the pushed origin/master
```

It reads the server's SSH settings from `SPG_DEPLOY_*` variables, either in
your environment or in a gitignored `.env`. Copy `.env.example` to `.env` and
fill it in once.

`--deploy` refuses uncommitted changes or a checkout that differs from
`origin/master`. It backs up the live file to
`~/site-releases/spg/<release>/` on the server, swaps the new one in with a
rename, and checks that the URL serves it. To undo, run that release's
`rollback.sh` over SSH (the script prints the exact command).
