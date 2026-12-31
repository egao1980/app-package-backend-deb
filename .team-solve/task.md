---
system: app-package-backend-deb
test-system: app-package-backend-deb/tests
brief: .team-solve/brief.md
---

# app-package-backend-deb 0.1.0: `.deb` packages (cl-stack#1465, first slice)

Implement `deb-backend` for `app-package-protocol` 0.1.0 (published; README at https://github.com/egao1980/app-package-protocol) so that `app-package-backend-deb/tests` passes.

`.team-solve/brief.md` is a snapshot of cl-stack `docs/capabilities/app-package.md`; its section "Backend: `.deb`" plus the protocol sections are the specification. `tests/` is the sealed contract. `src/package.lisp` is a skeleton: keep its exports, add files and the `.asd` components, and rewrite `README.md` for the real API (the scaffold's text is a placeholder), with one worked example.

## Details the tests rely on (they refine the brief)

- `(make-deb-backend &key architecture (section "utils") (priority "optional"))`; readers `deb-backend-section`, `deb-backend-priority`.
- `application-problems append (application (backend deb-backend))` leaves the application argument unspecialised, so the protocol's problems come first. Kinds, in this order: `:missing-maintainer`, `:missing-summary`, `:bad-version` (subject the application).
- `control-file`: fields in the brief's order, `Key: value` lines, `Depends` and `Homepage` only when there is something, `Installed-Size` = the staged files' sizes summed, in KiB, rounded up. The description's paragraphs become continuation lines (one space, then the line; an empty line is ` .`). The text ends with a newline. So does every text file here.
- `desktop-file`: NIL without a desktop entry. Lines in this order: `[Desktop Entry]`, `Type=Application`, `Name=` (the entry's name, else the display name), `Comment=` (the entry's comment, else the summary; left out when neither), `Exec=` (absolute path of the primary entry point, its arguments, then ` %U` when there are mime types or URL schemes), `Icon=<name>` (only with an icon set), `Terminal=true|false`, then `Categories=`, `Keywords=`, `MimeType=` only when non-empty, each value `;`-terminated.
- `systemd-unit application service backend`: exactly the lines of `tests/text-test.lisp`. `Description=` is the service's description, else its name. `After=`/`Wants=network-online.target` for `:network` in `:after`; another element of `:after` is taken as a unit name for `After=`. `Environment="K=V"` one line per pair. `WorkingDirectory=` is the absolute directory of the role. `[Install]` is always there: `multi-user.target` for system scope, `default.target` for user scope. A user-scope log file is `%L/<name>/<file>`.
- `maintainer-script application backend phase`: NIL when the phase has neither generated commands nor a `:sh` hook. Generated commands: `postinst` and `postrm` `systemctl daemon-reload` when the package has a system-scope unit; `postinst` `systemctl enable --now <unit>` per `:auto` system service; `prerm` `systemctl disable --now <unit>` per system service. Each guarded by `[ -d /run/systemd/system ]`.
- `stage-application`: `stage-payloads`, then the files of the brief. Icon sizes: those of 16 24 32 48 64 128 256 512 that do not exceed `icon-set-largest-size` (at least 16). The command wrapper is `#!/bin/sh` then `exec <absolute executable> <arguments> "$@"`, mode 755. A service's working directory is staged as a directory.
- `build-package`: primary method on `deb-backend`; `debian-binary` is `2.0` and a newline; members and their order as the brief says; `md5sums` lines are `<md5>  <path>` (two spaces, no leading `./`), sorted by path string; `conffiles` lists the staged files under `etc/` as absolute paths. Archives through `compression-protocol:write-archive-bytes` (`:ar`, `:tar.gz`) with its default (fixed) dates; MD5 through `crypto-protocol:digest`. Returns `make-package-result`.
- Capabilities: every feature of the brief's table except `:signing`.

## Working rules (workspace)

- Lisp files (`.lisp`, `.asd`) are read and edited with the `lisp-code` MCP tools only (`source-*`, `edit`); paths are relative to the workspace root `D:\work\cl-workspace`, so this repository is `lane-app-package-backend-deb-app-package-win-5d08/…`. No Edit, Write or sed on Lisp files, no generic grep over them.
- One live image for the loop: `repl-spawn` with a connection name of your own (prefix `app-package-deb-`), `directory` this repository, `command` `cl-repo run -- ros +Q run --` (the first spawn may time out while it syncs: check `repl-list` before spawning again); pass `connection` on every call; `repl-compile` changed forms and rerun the focused test there. Bind `*standard-output*` to a broadcast stream around `asdf:load-system`. Disconnect with `kill` before you return, and stop only processes you started, by process id.
- Shell commands run through `pwsh D:\work\cl-workspace\scripts\run_cmd.ps1 -- …` (PowerShell, not Git Bash). Do not commit, push or open PRs: the coordinator does.
- Use only what `app-package-protocol`, `compression-protocol`, `crypto-protocol` and `image-protocol` export; no `pkg::internal`. Something missing from the protocol's public interface: stop and say what, do not work around it. No new third-party dependencies; no private archive or digest code. Dependency floors as `(:version "name" "x.y.z")`.
- Conditions and restarts are the protocol's. Docstrings on every exported function.
- Install nothing on the machine. Do not touch `tests/`, this file or the brief.
