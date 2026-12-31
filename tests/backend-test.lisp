(in-package #:app-package-backend-deb/tests)

(deftest the-deb-backend
  (let ((backend (make-deb-backend)))
    (ok (typep backend 'deb-backend))
    (ok (typep backend 'package-backend))
    (ok (eq :deb (backend-format backend)))
    (ok (eq :linux (backend-os backend)))
    (ok (member (backend-architecture backend) '("amd64" "arm64") :test #'equal))
    (ok (equal "utils" (deb-backend-section backend)))
    (ok (equal "optional" (deb-backend-priority backend))))
  (let ((backend (make-deb-backend :architecture "arm64" :section "net"
                                   :priority "extra")))
    (ok (equal "arm64" (backend-architecture backend)))
    (ok (equal "net" (deb-backend-section backend)))
    (ok (equal "extra" (deb-backend-priority backend)))))

(deftest everything-but-signing-is-expressible
  (with-fixture (dir temp-dir)
    (let ((backend (amd64)))
      (ok (null (set-exclusive-or
                 '(:console-entry-point :gui-entry-point :commands-on-path
                   :icons :desktop-entry :file-associations :url-schemes
                   :autostart :service-system-scope :service-user-scope
                   :service-restart :service-restart-delay
                   :service-user-account :service-environment
                   :service-working-directory :service-dependencies
                   :service-log-file :os-requirements :install-hooks)
                 (backend-capabilities backend))))
      (ok (null (unsupported-features (full-application dir) backend)))
      (let ((signed (simple-application
                     dir :signing (make-signing
                                   :identity (stack-secrets:make-secret-ref
                                              :name "gpg" :key "id")))))
        (ok (equal '(:signing)
                   (mapcar #'unsupported-feature-name
                           (unsupported-features signed backend))))))))

(deftest role-directories-follow-the-file-system-hierarchy
  (with-fixture (dir temp-dir)
    (let ((app (simple-application dir))
          (backend (amd64)))
      (flet ((directory-of (role) (role-directory backend app role)))
        (ok (equal "usr/lib/hello/" (directory-of :program)))
        (ok (equal "usr/lib/hello/" (directory-of :helper)))
        (ok (equal "usr/lib/hello/lib/" (directory-of :library)))
        (ok (equal "usr/share/hello/" (directory-of :resource)))
        (ok (equal "usr/share/doc/hello/" (directory-of :documentation)))
        (ok (equal "usr/share/doc/hello/" (directory-of :license)))
        (ok (equal "etc/hello/" (directory-of :configuration)))
        (ok (equal "var/lib/hello/" (directory-of :data)))))))

(deftest the-file-name-is-debians
  (with-fixture (dir temp-dir)
    (ok (equal "hello_1.2.3_amd64.deb"
               (package-file-name (simple-application dir) (amd64))))
    (ok (equal "hello_1.2.3_arm64.deb"
               (package-file-name (simple-application dir)
                                  (make-deb-backend :architecture "arm64"))))))

(deftest what-a-deb-requires
  (with-fixture (dir temp-dir)
    (flet ((kinds (app)
             (mapcar #'problem-kind (application-problems app (amd64)))))
      (ok (null (kinds (simple-application dir))))
      (ok (null (kinds (full-application dir))))
      (ok (equal '(:missing-maintainer)
                 (kinds (simple-application dir :maintainer nil))))
      (ok (equal '(:missing-summary)
                 (kinds (simple-application dir :summary nil))))
      (ok (equal '(:bad-version)
                 (kinds (simple-application dir :version "v1.2")))
          "a Debian version starts with a digit")
      (ok (equal '(:missing-entry-point :missing-maintainer)
                 (kinds (simple-application dir :maintainer nil
                                                :entry-points '())))
          "the protocol's problems come first")
      (ok (signals (setf *sink* (validate-application
                                 (simple-application dir :maintainer nil)
                                 (amd64)))
                   'invalid-application)))))
