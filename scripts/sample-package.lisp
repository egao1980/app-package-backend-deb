;;;; Builds dist/sample/apkg-sample_1.0.0_<arch>.deb: a shell program with a
;;;; command on the PATH, a desktop entry, icons and a system service.  CI
;;;; installs it with dpkg, runs it, checks the unit and removes it; see
;;;; .github/workflows/test.yml and scripts/check-deb.sh.
;;;;
;;;;   cl-repo run -- sbcl --non-interactive --load scripts/sample-package.lisp

(require "asdf")
(asdf:load-system "app-package-backend-deb")
(asdf:load-system "compression-backend-chipz")
(asdf:load-system "image-backend-lisp")

(defpackage #:apkg-sample
  (:use #:cl #:app-package-protocol #:app-package-backend-deb))

(in-package #:apkg-sample)

(defparameter *program*
  (format nil "~{~A~%~}"
          '("#!/bin/sh"
            "if [ \"$1\" = --serve ]; then"
            "  echo \"apkg-sample serving\""
            "  while :; do sleep 5; done"
            "fi"
            "echo \"apkg-sample says hello: $*\"")))

(defun icon (side)
  (image-protocol:encode-image
   (image-protocol:make-image
    :width side :height side :format :rgba
    :pixels (make-array (* 4 side side) :element-type '(unsigned-byte 8)
                                        :initial-element 160))
   :png))

(defparameter *application*
  (make-application
   :name "apkg-sample" :version "1.0.0" :display-name "Packaging sample"
   :maintainer "cl-stack <noreply@example.org>"
   :summary "Sample package written by app-package-backend-deb"
   :description "Installed and removed again by the backend's CI."
   :homepage "https://github.com/egao1980/app-package-backend-deb"
   :payloads (list (make-payload :source *program* :role :program
                                 :destination "apkg-sample")
                   (make-payload :source "greeting=hello" :role :configuration
                                 :destination "sample.conf"))
   :entry-points (list (make-entry-point :name "apkg-sample"
                                         :executable "apkg-sample" :on-path t))
   :icons (make-icon-set :sources (list (icon 64)))
   :desktop-entry (make-desktop-entry :categories '("Utility"))
   :services (list (make-service :name "apkg-sample-daemon"
                                 :description "Packaging sample daemon"
                                 :entry-point "apkg-sample"
                                 :arguments '("--serve")
                                 :restart :on-failure :restart-delay 2
                                 :working-directory :data
                                 :log '(:file "daemon.log")))
   :hooks (list (make-hook :phase :post-install :shell :sh
                           :script "echo apkg-sample configured"))))

(let* ((architecture (or (uiop:getenv "DEB_ARCHITECTURE") "amd64"))
       (result (build-package *application*
                              (make-deb-backend :architecture architecture)
                              :output-directory (merge-pathnames "dist/sample/"
                                                                 (uiop:getcwd))
                              :overwrite t)))
  (format t "~A~%~D bytes, sha256 ~A~%"
          (package-result-path result) (package-result-size result)
          (package-result-checksum result)))
