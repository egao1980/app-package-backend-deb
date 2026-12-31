(in-package #:app-package-backend-deb/tests)

(defun control-fields (text)
  "The (key . value) pairs of a control file, continuation lines dropped."
  (loop for line in (lines text)
        for colon = (position #\: line)
        when (and colon (plusp (length line)) (char/= #\Space (char line 0)))
          collect (cons (subseq line 0 colon)
                        (string-left-trim " " (subseq line (1+ colon))))))

(defun installed-size (application backend)
  "KiB of the staged files, rounded up."
  (ceiling (loop for entry in (tree-entries (stage-application application backend))
                 when (eq :file (tree-entry-type entry))
                   sum (tree-entry-size entry))
           1024))

(deftest the-control-file
  (with-fixture (dir temp-dir)
    (let* ((app (full-application dir))
           (backend (amd64))
           (text (control-file app backend))
           (fields (control-fields text)))
      (ok (equal '("Package" "Version" "Architecture" "Maintainer"
                   "Installed-Size" "Depends" "Section" "Priority" "Homepage"
                   "Description")
                 (mapcar #'car fields)))
      (flet ((field (name) (cdr (assoc name fields :test #'equal))))
        (ok (equal "hello" (field "Package")))
        (ok (equal "1.2.3" (field "Version")))
        (ok (equal "amd64" (field "Architecture")))
        (ok (equal "Jane Doe <jane@example.org>" (field "Maintainer")))
        (ok (equal (princ-to-string (installed-size app backend))
                   (field "Installed-Size")))
        (ok (equal "libc6 (>= 2.31), libgtk-3-0" (field "Depends"))
            "requirements of format :deb only")
        (ok (equal "utils" (field "Section")))
        (ok (equal "optional" (field "Priority")))
        (ok (equal "https://example.org/hello" (field "Homepage")))
        (ok (equal "Says hello" (field "Description"))))
      (ok (equal '("Description: Says hello"
                   " First paragraph line."
                   " ."
                   " Second paragraph."
                   "")
                 (last (lines text) 5))
          "the long description is folded; the file ends with a newline"))
    (let* ((app (simple-application dir))
           (fields (control-fields (control-file app (amd64)))))
      (ok (equal '("Package" "Version" "Architecture" "Maintainer"
                   "Installed-Size" "Section" "Priority" "Description")
                 (mapcar #'car fields))
          "no Depends and no Homepage when there is none"))))

(deftest the-desktop-file
  (with-fixture (dir temp-dir)
    (ok (equal '("[Desktop Entry]"
                 "Type=Application"
                 "Name=Hello"
                 "Comment=Says hello"
                 "Exec=/usr/lib/hello/hello %U"
                 "Icon=hello"
                 "Terminal=false"
                 "Categories=Utility;"
                 "Keywords=greeting;"
                 "MimeType=text/x-hello;x-scheme-handler/hello;"
                 "")
               (lines (desktop-file (full-application dir) (amd64)))))
    (ok (equal '("[Desktop Entry]"
                 "Type=Application"
                 "Name=Greeter"
                 "Comment=Says hello"
                 "Exec=/usr/lib/hello/hello"
                 "Terminal=true"
                 "")
               (lines (desktop-file
                       (simple-application
                        dir :desktop-entry (make-desktop-entry :name "Greeter"))
                       (amd64))))
        "a console program, no icon, no lists")
    (ok (null (desktop-file (simple-application dir) (amd64))))))

(deftest the-systemd-units
  (with-fixture (dir temp-dir)
    (let ((app (full-application dir))
          (backend (amd64)))
      (ok (equal '("[Unit]"
                   "Description=Hello daemon"
                   "After=network-online.target"
                   "Wants=network-online.target"
                   ""
                   "[Service]"
                   "Type=simple"
                   "ExecStart=/usr/lib/hello/hello --serve"
                   "Restart=on-failure"
                   "RestartSec=5"
                   "User=hello"
                   "Environment=\"HELLO_MODE=daemon\""
                   "WorkingDirectory=/var/lib/hello"
                   "LogsDirectory=hello"
                   "StandardOutput=append:/var/log/hello/daemon.log"
                   "StandardError=append:/var/log/hello/daemon.log"
                   ""
                   "[Install]"
                   "WantedBy=multi-user.target"
                   "")
                 (lines (systemd-unit app (first (application-services app))
                                      backend))))
      (ok (equal '("[Unit]"
                   "Description=hello-agent"
                   ""
                   "[Service]"
                   "Type=simple"
                   "ExecStart=/usr/lib/hello/hello"
                   "Restart=no"
                   ""
                   "[Install]"
                   "WantedBy=default.target"
                   "")
                 (lines (systemd-unit app (second (application-services app))
                                      backend)))
          "a user service with defaults"))
    (let* ((service (make-service :name "hello-daemon" :entry-point "hello"
                                  :restart :always))
           (app (simple-application dir :services (list service))))
      (ok (member "Restart=always" (lines (systemd-unit app service (amd64)))
                  :test #'equal)))))

(deftest the-maintainer-scripts
  (with-fixture (dir temp-dir)
    (let ((app (full-application dir))
          (backend (amd64)))
      (let ((postinst (maintainer-script app backend :post-install)))
        (ok (equal "#!/bin/sh" (first (lines postinst))))
        (ok (equal "set -e" (second (lines postinst))))
        (ok (search "[ -d /run/systemd/system ]" postinst)
            "systemctl runs only where systemd does")
        (ok (search "systemctl daemon-reload" postinst))
        (ok (search "systemctl enable --now hello-daemon.service" postinst))
        (ok (not (search "hello-agent" postinst))
            "user services are not enabled by the package")
        (ok (search "echo configured" postinst))
        (ok (not (search "Write-Host" postinst)) "hooks of other shells stay out")
        (ok (< (search "systemctl enable" postinst)
               (search "echo configured" postinst))
            "the user's hook follows the generated part")
        (ok (equal "" (first (last (lines postinst)))) "ends with a newline"))
      (let ((prerm (maintainer-script app backend :pre-remove)))
        (ok (equal "#!/bin/sh" (first (lines prerm))))
        (ok (search "systemctl disable --now hello-daemon.service" prerm)))
      (ok (search "systemctl daemon-reload"
                  (maintainer-script app backend :post-remove)))
      (ok (null (maintainer-script app backend :pre-install))))
    (let ((app (simple-application dir))
          (backend (amd64)))
      (dolist (phase '(:pre-install :post-install :pre-remove :post-remove))
        (ok (null (maintainer-script app backend phase))
            (format nil "nothing to do in ~(~A~)" phase))))
    (let* ((service (make-service :name "hello-daemon" :entry-point "hello"
                                  :start :manual))
           (app (simple-application dir :services (list service)))
           (postinst (maintainer-script app (amd64) :post-install)))
      (ok (search "systemctl daemon-reload" postinst))
      (ok (not (search "systemctl enable" postinst))
          "a manual service is installed, not enabled"))))
