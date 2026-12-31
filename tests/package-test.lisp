(in-package #:app-package-backend-deb/tests)

(defun file-paths (tree)
  (sort (loop for entry in (tree-entries tree)
              when (eq :file (tree-entry-type entry))
                collect (tree-entry-path entry))
        #'string<))

(deftest the-staged-tree
  (with-fixture (dir temp-dir)
    (let* ((app (full-application dir))
           (backend (amd64))
           (tree (stage-application app backend)))
      (ok (equal '("etc/hello/app.conf"
                   "etc/xdg/autostart/hello.desktop"
                   "usr/bin/helloctl"
                   "usr/lib/hello/app-package.sexp"
                   "usr/lib/hello/hello"
                   "usr/lib/hello/lib/libfoo.so"
                   "usr/lib/systemd/system/hello-daemon.service"
                   "usr/lib/systemd/user/hello-agent.service"
                   "usr/share/applications/hello.desktop"
                   "usr/share/hello/www/index.html"
                   "usr/share/icons/hicolor/16x16/apps/hello.png"
                   "usr/share/icons/hicolor/24x24/apps/hello.png"
                   "usr/share/icons/hicolor/32x32/apps/hello.png"
                   "usr/share/icons/hicolor/48x48/apps/hello.png"
                   "usr/share/icons/hicolor/64x64/apps/hello.png")
                 (file-paths tree))
          "icon sizes stop at the largest source (64)")
      (flet ((mode (path) (tree-entry-mode (tree-entry tree path))))
        (ok (eql #o755 (mode "usr/lib/hello/hello")))
        (ok (eql #o755 (mode "usr/bin/helloctl")))
        (ok (eql #o644 (mode "usr/share/applications/hello.desktop")))
        (ok (eql #o644 (mode "usr/lib/systemd/system/hello-daemon.service")))
        (ok (eql #o644 (mode "etc/hello/app.conf"))))
      (ok (equal '("#!/bin/sh"
                   "exec /usr/lib/hello/hello --ctl \"$@\""
                   "")
                 (lines (tree-file-string tree "usr/bin/helloctl"))))
      (ok (equal (desktop-file app backend)
                 (tree-file-string tree "usr/share/applications/hello.desktop")))
      (ok (equal (desktop-file app backend)
                 (tree-file-string tree "etc/xdg/autostart/hello.desktop")))
      (ok (equal (systemd-unit app (first (application-services app)) backend)
                 (tree-file-string
                  tree "usr/lib/systemd/system/hello-daemon.service")))
      (ok (eq :directory (tree-entry-type (tree-entry tree "var/lib/hello")))
          "a service's working directory exists")
      (let ((image (image-protocol:decode-image
                    (tree-entry-octets
                     (tree-entry tree "usr/share/icons/hicolor/48x48/apps/hello.png")))))
        (ok (= 48 (image-protocol:image-width image)))
        (ok (= 48 (image-protocol:image-height image))))
      (let ((layout (let ((*read-eval* nil))
                      (read-from-string
                       (tree-file-string tree "usr/lib/hello/app-package.sexp")))))
        (ok (eq :deb (getf layout :format)))
        (ok (equal "../../share/hello/"
                   (cdr (assoc :resource (getf layout :roles)))))))
    (ok (equal '("usr/lib/hello/app-package.sexp"
                 "usr/lib/hello/hello"
                 "usr/lib/hello/lib/libfoo.so")
               (file-paths (stage-application (simple-application dir) (amd64))))
        "a plain program has nothing else")))

(deftest a-log-file-has-its-directory
  ;; systemd opens the log file before it makes LogsDirectory=: seen as
  ;; status=209/STDOUT on a real install.
  (with-fixture (dir temp-dir)
    (let ((tree (stage-application (full-application dir) (amd64))))
      (ok (eq :directory (tree-entry-type (tree-entry tree "var/log/hello")))))
    (let ((tree (stage-application (simple-application dir) (amd64))))
      (ok (null (tree-entry tree "var/log/hello"))))))

(defun members (archive)
  (mapcar #'compression-protocol:archive-entry-name
          (compression-protocol:archive-entries archive)))

(defun member-entry (archive name)
  (find name (compression-protocol:archive-entries archive) :test #'equal
        :key #'compression-protocol:archive-entry-name))

(deftest the-deb-file
  (with-fixture (dir temp-dir)
    (let* ((app (full-application dir))
           (backend (amd64))
           (result (build-package app backend
                                  :output-directory (merge-pathnames "out/" dir)))
           (path (package-result-path result))
           (deb (compression-protocol:open-archive (file-octets path) :format :ar)))
      (ok (equal "hello_1.2.3_amd64.deb" (file-namestring path)))
      (ok (eq :deb (package-result-format result)))
      (ok (= 64 (length (package-result-checksum result))))
      (ok (equal "!<arch>" (text (subseq (file-octets path) 0 7))))
      (ok (equal '("debian-binary" "control.tar.gz" "data.tar.gz") (members deb)))
      (ok (equal (format nil "2.0~%")
                 (text (compression-protocol:read-entry deb "debian-binary"))))
      (let ((control (compression-protocol:open-archive
                      (compression-protocol:read-entry deb "control.tar.gz")
                      :format :tar.gz)))
        (ok (equal '("./" "./control" "./md5sums" "./conffiles" "./postinst"
                     "./prerm" "./postrm")
                   (members control)))
        (ok (equal (control-file app backend)
                   (text (compression-protocol:read-entry control "./control"))))
        (ok (equal (maintainer-script app backend :post-install)
                   (text (compression-protocol:read-entry control "./postinst"))))
        (ok (eql #o755 (compression-protocol:archive-entry-mode
                        (member-entry control "./postinst"))))
        (ok (eql #o755 (compression-protocol:archive-entry-mode
                        (member-entry control "./prerm"))))
        (ok (eql #o644 (compression-protocol:archive-entry-mode
                        (member-entry control "./control"))))
        (ok (equal (format nil "/etc/hello/app.conf~%")
                   (text (compression-protocol:read-entry control "./conffiles"))))
        (let ((sums (lines (text (compression-protocol:read-entry control
                                                                  "./md5sums"))))
              (tree (stage-application app backend)))
          (ok (= (1+ (length (file-paths tree))) (length sums))
              "one line per data file, and the final newline")
          (ok (member (format nil "~A  usr/lib/hello/hello"
                              (hex (crypto-protocol:digest (ascii "#!/bin/sh")
                                                           :algorithm :md5)))
                      sums :test #'equal))
          (ok (equal (file-paths tree)
                     (mapcar (lambda (line) (subseq line 34))
                             (butlast sums)))
              "in path order")))
      (let* ((data (compression-protocol:open-archive
                    (compression-protocol:read-entry deb "data.tar.gz")
                    :format :tar.gz))
             (names (members data)))
        (ok (equal "./" (first names)))
        (ok (every (lambda (name) (eql 0 (search "./" name))) names))
        (ok (member "./usr/" names :test #'equal) "directories are members")
        (ok (member "./usr/lib/hello/" names :test #'equal))
        (ok (member "./var/lib/hello/" names :test #'equal))
        (ok (equalp (ascii "#!/bin/sh")
                    (compression-protocol:read-entry data "./usr/lib/hello/hello")))
        (ok (eql #o755 (compression-protocol:archive-entry-mode
                        (member-entry data "./usr/lib/hello/hello"))))
        (ok (eql #o644 (compression-protocol:archive-entry-mode
                        (member-entry data "./etc/hello/app.conf"))))
        (ok (eql #o755 (compression-protocol:archive-entry-mode
                        (member-entry data "./usr/"))))))))

(deftest a-plain-package-has-no-scripts
  (with-fixture (dir temp-dir)
    (let* ((result (build-package (simple-application dir) (amd64)
                                  :output-directory dir))
           (deb (compression-protocol:open-archive
                 (file-octets (package-result-path result)) :format :ar))
           (control (compression-protocol:open-archive
                     (compression-protocol:read-entry deb "control.tar.gz")
                     :format :tar.gz)))
      (ok (equal '("./" "./control" "./md5sums") (members control))))))

(deftest building-is-repeatable
  (with-fixture (dir temp-dir)
    (let* ((app (full-application dir))
           (one (build-package app (amd64)
                               :output-directory (merge-pathnames "one/" dir)))
           (two (build-package app (amd64)
                               :output-directory (merge-pathnames "two/" dir))))
      (ok (equal (package-result-checksum one) (package-result-checksum two))
          "the same description gives the same bytes"))))

(deftest signing-is-a-warning-for-now
  (with-fixture (dir temp-dir)
    (let* ((warned '())
           (app (simple-application
                 dir :signing (make-signing
                               :identity (stack-secrets:make-secret-ref
                                          :name "gpg" :key "id"))))
           (result (handler-bind ((unsupported-feature
                                    (lambda (c)
                                      (push (unsupported-feature-name c) warned)
                                      (muffle-warning c))))
                     (build-package app (amd64) :output-directory dir))))
      (ok (equal '(:signing) warned))
      (ok (uiop:file-exists-p (package-result-path result))))))
