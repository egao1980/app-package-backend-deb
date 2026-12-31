# app-package-backend-deb

Debian packages for [app-package-protocol](https://github.com/egao1980/app-package-protocol): describe an application once, get a `.deb` with its commands, desktop entry, icons, systemd units and maintainer scripts. The archive is written in Lisp, so no `dpkg` is needed and a package can be built on any OS. Only the executable inside has to be a Linux one.

## Load

```lisp
(asdf:load-system "app-package-backend-deb")
(asdf:load-system "compression-backend-chipz") ; a deflate codec, for the tarballs
(asdf:load-system "image-backend-lisp")        ; a PNG codec, when there are icons
```

The codecs are your choice: any compression-protocol and image-protocol backends will do.

## Example

A program with a command on the PATH and a system service. The payload here is a literal script; a real one is usually the directory that `cl-repo bundle` writes, `(make-payload :source #p"dist/hello/" :role :program)`.

```lisp
(defpackage #:my-packaging
  (:use #:cl #:app-package-protocol #:app-package-backend-deb))
(in-package #:my-packaging)

(defparameter *app*
  (make-application
   :name "hello" :version "1.2.3"
   :maintainer "Jane Doe <jane@example.org>" :summary "Says hello"
   :payloads (list (make-payload :source (format nil "#!/bin/sh~%echo hello \"$@\"~%")
                                 :role :program :destination "hello"))
   :entry-points (list (make-entry-point :name "hello" :executable "hello"
                                         :on-path t))
   :services (list (make-service :name "hello-daemon" :entry-point "hello"
                                 :arguments '("--serve") :restart :on-failure
                                 :after '(:network)))
   :requirements (list (make-requirement :format :deb :name "libc6"
                                         :version ">= 2.31"))))

(defparameter *backend* (make-deb-backend :architecture "amd64"))

(validate-application *app* *backend*)          ; => T

(princ (systemd-unit *app* (first (application-services *app*)) *backend*))
;; [Unit]
;; Description=hello-daemon
;; After=network-online.target
;; Wants=network-online.target
;;
;; [Service]
;; Type=simple
;; ExecStart=/usr/lib/hello/hello --serve
;; Restart=on-failure
;;
;; [Install]
;; WantedBy=multi-user.target

(package-result-path
 (build-package *app* *backend* :output-directory #p"dist/"))
;; => dist/hello_1.2.3_amd64.deb
```

The same description always gives the same bytes: dates in the archives are fixed.

## The backend

`(make-deb-backend &key architecture (section "utils") (priority "optional"))`

`architecture` is Debian's name for it (`"amd64"`, `"arm64"`); the default is this machine's. `deb-backend-section` and `deb-backend-priority` read the other two.

| Payload role | Directory |
|------|-----------|
| `:program`, `:helper` | `usr/lib/<name>/` |
| `:library` | `usr/lib/<name>/lib/` |
| `:resource` | `usr/share/<name>/` |
| `:documentation`, `:license` | `usr/share/doc/<name>/` |
| `:configuration` | `etc/<name>/` (listed in `conffiles`) |
| `:data` | `var/lib/<name>/` |

## What is generated

| From | Files |
|------|-------|
| An entry point with `:on-path` | `usr/bin/<entry point>`, a shell script that runs the executable with its arguments and `"$@"` |
| The desktop entry | `usr/share/applications/<name>.desktop`; with `:autostart` also `etc/xdg/autostart/<name>.desktop` |
| The icon set | `usr/share/icons/hicolor/<s>x<s>/apps/<name>.png` for 16 24 32 48 64 128 256 512, up to the largest source |
| A service | `usr/lib/systemd/system/<service>.service` or `usr/lib/systemd/user/<service>.service`, and its working directory |
| Services and `:sh` hooks | `preinst`, `postinst`, `prerm`, `postrm`, each only when it has something to do |

The scripts reload systemd, enable and start `:auto` system services, and disable and stop system services before removal. They call `systemctl` only where systemd runs. A service that cannot start fails the installation; one that cannot stop does not block removal. Units of `:user` scope are installed but not enabled: each user runs `systemctl --user enable --now <service>`. Hooks for other shells are ignored.

Arguments and environment values are quoted for the file they go into, so spaces, quotes, `$` and `%` reach the program unchanged.

## The text files as strings

To look at a file or test it without unpacking a package:

| Function | Returns |
|----------|---------|
| `(control-file application backend)` | the control file |
| `(desktop-file application backend)` | the `.desktop` file, or NIL without a desktop entry |
| `(systemd-unit application service backend)` | the unit file of a service |
| `(maintainer-script application backend phase)` | the script of `:pre-install`, `:post-install`, `:pre-remove` or `:post-remove`, or NIL when it has nothing to do |

## Problems and capabilities

`validate-application` and `build-package` signal the protocol's `invalid-application`. Besides the protocol's own problems it can hold:

| Kind | Meaning |
|------|---------|
| `:missing-maintainer` | the application has no `:maintainer` |
| `:missing-summary` | the application has no `:summary` |
| `:bad-version` | the version does not start with a digit, or has a character other than letters, digits and `. + ~ : -` |

Staging, and the functions above, signal the same error when there is no executable to run, for example for a service that names an unknown entry point.

The backend can express every feature of the protocol except `:signing`: a description with a signing identity gives a warning and an unsigned package.

## Develop

```sh
cl-repo test
```

## Checking a package

`scripts/check-deb.sh <package.deb> [<program in the package> [args...]]` checks a package with dpkg's own tools without installing it: `dpkg-deb --info` and `--contents`, a rebuild of the same tree by `dpkg-deb` compared on control fields, file list, modes, owner ids and sizes, `md5sums`, the scripts' syntax, `desktop-file-validate`, `systemd-analyze verify` and `lintian` where they are installed, and a run of one program from a scratch root. CI (job `install`) runs it on `scripts/sample-package.lisp`'s package, then installs that package with `dpkg -i`, runs its command, checks the unit is enabled and active, and removes and purges it.

