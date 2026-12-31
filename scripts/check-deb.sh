#!/bin/sh
# Check a .deb written by app-package-backend-deb against dpkg's own tools,
# without installing it: what dpkg-deb reads, a rebuild of the same tree with
# dpkg-deb for comparison (control fields, file list, modes), md5sums, the
# maintainer scripts' syntax, lintian when it is installed, and an extraction
# into a scratch root from which a program is run.
#
#   scripts/check-deb.sh <package.deb> [<path of a program in the package> [args...]]
#
# Needs dpkg-deb and fakeroot. Exit 0 when every check passes.
set -eu

deb=$1
shift
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0
note() { printf '%s\n' "$*"; }
bad() { printf 'FAIL: %s\n' "$*"; fail=1; }

note "== dpkg-deb --info"
dpkg-deb --info "$deb"
note "== dpkg-deb --contents"
dpkg-deb --contents "$deb"

note "== the same tree rebuilt by dpkg-deb"
fakeroot sh -c "dpkg-deb -R '$deb' '$work/tree' && dpkg-deb --build --root-owner-group '$work/tree' '$work/rebuilt.deb'" >/dev/null
for field in Package Version Architecture Maintainer Installed-Size Depends Section Priority Homepage Description; do
  ours=$(dpkg-deb -f "$deb" "$field")
  theirs=$(dpkg-deb -f "$work/rebuilt.deb" "$field")
  if [ "$ours" = "$theirs" ]; then note "field $field: same"; else bad "field $field differs"; fi
done
# Mode, owner and name of every member; size too. Dates differ by design.
# Owners are compared by id: this backend's tar members carry uid and gid 0
# with no user name, dpkg-deb's carry the name root as well.
ids() { sed 's#root/root#0/0#'; }
listing() { dpkg-deb --contents "$1" | awk '{ print $1, $2, $3, $6 }' | ids | sort -k4; }
listing "$deb" > "$work/ours.list"
listing "$work/rebuilt.deb" > "$work/theirs.list"
if diff "$work/ours.list" "$work/theirs.list" > "$work/list.diff"; then
  note "file list, modes, owner ids, sizes: same ($(wc -l < "$work/ours.list") members)"
else
  bad "file list differs"; cat "$work/list.diff"
fi
ctl() { dpkg-deb --ctrl-tarfile "$1" | tar -tvf - | awk '{ print $1, $2, $6 }' | ids | sort -k3; }
ctl "$deb" > "$work/ours.ctl"
ctl "$work/rebuilt.deb" > "$work/theirs.ctl"
if diff "$work/ours.ctl" "$work/theirs.ctl" > "$work/ctl.diff"; then
  note "control members and modes: same ($(wc -l < "$work/ours.ctl") members)"
else
  bad "control members differ"; cat "$work/ctl.diff"
fi

note "== md5sums"
if (cd "$work/tree" && md5sum --quiet -c DEBIAN/md5sums); then note "md5sums: every file matches"; else bad "md5sums"; fi

note "== maintainer scripts"
for script in preinst postinst prerm postrm; do
  if [ -f "$work/tree/DEBIAN/$script" ]; then
    if sh -n "$work/tree/DEBIAN/$script"; then note "$script: syntax ok"; else bad "$script syntax"; fi
  fi
done

note "== desktop entry and units"
for file in "$work"/tree/usr/share/applications/*.desktop; do
  [ -f "$file" ] || continue
  if command -v desktop-file-validate >/dev/null 2>&1; then
    if desktop-file-validate "$file"; then note "$(basename "$file"): valid"; else bad "$(basename "$file")"; fi
  else
    note "$(basename "$file"): desktop-file-validate is not installed, skipped"
  fi
done
for unit in "$work"/tree/usr/lib/systemd/system/*.service "$work"/tree/usr/lib/systemd/user/*.service; do
  [ -f "$unit" ] || continue
  if command -v systemd-analyze >/dev/null 2>&1; then
    # verify reads the file only; a missing user or executable is reported, not fatal here
    systemd-analyze verify "$unit" 2>&1 | sed 's/^/  /' || true
    note "$(basename "$unit"): read by systemd-analyze verify"
  else
    note "$(basename "$unit"): systemd-analyze is not installed, skipped"
  fi
done

note "== lintian"
if command -v lintian >/dev/null 2>&1; then
  lintian "$deb" || true
else
  note "lintian is not installed, skipped"
fi

if [ $# -gt 0 ]; then
  program=$1
  shift
  note "== run $program from a scratch root"
  dpkg-deb -x "$deb" "$work/root"
  if "$work/root/$program" "$@"; then note "program exit 0"; else bad "program failed"; fi
fi

if [ "$fail" -eq 0 ]; then note "ALL CHECKS PASSED"; else note "SOME CHECKS FAILED"; fi
exit "$fail"
