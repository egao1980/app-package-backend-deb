(in-package #:app-package-backend-deb)

;;; The files of the package that are not payloads.

(defun stage-commands (tree application backend)
  "A shell script in usr/bin/ for each entry point on the PATH."
  (dolist (entry-point (application-entry-points application))
    (when (entry-point-on-path entry-point)
      (tree-add-file tree
                     (format nil "usr/bin/~A" (entry-point-name entry-point))
                     (format nil "#!/bin/sh~%exec ~A \"$@\"~%"
                             (command-line #'sh-word entry-point
                                           application backend))
                     :mode #o755))))

(defun stage-desktop-entry (tree application backend)
  (let ((text (desktop-file application backend))
        (name (application-name application)))
    (when text
      (tree-add-file tree (format nil "usr/share/applications/~A.desktop" name)
                     text)
      (when (desktop-entry-autostart (application-desktop-entry application))
        (tree-add-file tree (format nil "etc/xdg/autostart/~A.desktop" name)
                       text)))))

(defun stage-icons (tree application)
  "The hicolor sizes that do not exceed the largest source, at least 16."
  (let ((icons (application-icons application)))
    (when icons
      (loop with largest = (max 16 (icon-set-largest-size icons))
            for size in '(16 24 32 48 64 128 256 512)
            while (<= size largest)
            do (tree-add-file
                tree (format nil "usr/share/icons/hicolor/~Dx~:*~D/apps/~A.png"
                             size (application-name application))
                (icon-png icons size))))))

(defun stage-services (tree application backend)
  "The unit files, and the directories the services run in."
  (dolist (service (application-services application))
    (tree-add-file tree
                   (format nil "usr/lib/systemd/~(~A~)/~A"
                           (service-scope service) (unit-file-name service))
                   (systemd-unit application service backend))
    (let ((role (service-working-directory service)))
      (when role
        (let ((directory (role-directory backend application role)))
          ;; payloads or another service may have made it
          (unless (tree-entry tree directory)
            (tree-add-directory tree directory)))))))

(defmethod stage-application (application (backend deb-backend))
  (let ((tree (stage-payloads application backend)))
    (stage-commands tree application backend)
    (stage-desktop-entry tree application backend)
    (stage-icons tree application)
    (stage-services tree application backend)
    tree))
