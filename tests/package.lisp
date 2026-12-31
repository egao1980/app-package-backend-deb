(defpackage #:app-package-backend-deb/tests
  (:use #:cl #:rove #:app-package-protocol #:app-package-backend-deb)
  (:import-from #:rove-fixtures #:deffixture #:with-fixture #:yield))

(in-package #:app-package-backend-deb/tests)

(defvar *sink* nil
  "Results of calls whose value is not used, so the compiler keeps the call.")

(defvar *directory-counter* 0)

(deffixture temp-dir ()
  (let ((dir (merge-pathnames
              (format nil "app-package-deb-test-~36R-~D/"
                      (random (expt 36 8)) (incf *directory-counter*))
              (uiop:temporary-directory))))
    (ensure-directories-exist dir)
    (yield dir)
    (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore)))

(defun ascii (string)
  (map '(vector (unsigned-byte 8)) #'char-code string))

(defun text (octets)
  (map 'string #'code-char octets))

(defun write-file (directory relative content)
  (let ((path (merge-pathnames relative directory)))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (write-sequence (if (stringp content) (ascii content) content) out))
    path))

(defun file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((data (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence data in)
      data)))

(defun png (side)
  (image-protocol:encode-image
   (image-protocol:make-image
    :width side :height side :format :rgba
    :pixels (make-array (* 4 side side) :element-type '(unsigned-byte 8)
                                        :initial-element 128))
   :png))

(defun hex (octets)
  (format nil "~(~{~2,'0X~}~)" (coerce octets 'list)))

(defun lines (string)
  "STRING's lines. The text must end with a newline: the last element is \"\"."
  (uiop:split-string string :separator '(#\Newline)))

(defun make-dist (directory)
  (write-file directory "dist/hello" "#!/bin/sh")
  (write-file directory "dist/lib/libfoo.so" "ELF")
  (write-file directory "www/index.html" "<h1>hello</h1>")
  directory)

(defun simple-application (directory &rest overrides)
  "One console entry point, with what a .deb requires."
  (make-dist directory)
  (apply #'make-application
         (append overrides
                 (list :name "hello" :version "1.2.3"
                       :maintainer "Jane Doe <jane@example.org>"
                       :summary "Says hello"
                       :payloads (list (make-payload
                                        :source (merge-pathnames "dist/" directory)
                                        :role :program))
                       :entry-points (list (make-entry-point
                                            :name "hello"
                                            :executable "hello"))))))

(defun daemon-service ()
  (make-service :name "hello-daemon" :description "Hello daemon"
                :entry-point "hello" :arguments '("--serve")
                :restart :on-failure :restart-delay 5 :user "hello"
                :environment '(("HELLO_MODE" . "daemon"))
                :working-directory :data :after '(:network)
                :log '(:file "daemon.log")))

(defun agent-service ()
  (make-service :name "hello-agent" :entry-point "hello" :scope :user))

(defun full-application (directory)
  "A GUI application with a command, icons, a desktop entry, two services,
requirements and hooks."
  (simple-application
   directory
   :display-name "Hello" :identifier "org.example.hello"
   :vendor "Example Org" :license "MIT"
   :description (format nil "First paragraph line.~%~%Second paragraph.")
   :homepage "https://example.org/hello"
   :payloads (list (make-payload :source (merge-pathnames "dist/" directory)
                                 :role :program)
                   (make-payload :source (merge-pathnames "www/" directory)
                                 :role :resource :destination "www/")
                   (make-payload :source "key=value" :role :configuration
                                 :destination "app.conf"))
   :entry-points (list (make-entry-point :name "hello" :executable "hello"
                                         :kind :gui)
                       (make-entry-point :name "helloctl" :executable "hello"
                                         :arguments '("--ctl") :on-path t))
   :icons (make-icon-set :sources (list (png 64)))
   :desktop-entry (make-desktop-entry :categories '("Utility")
                                      :keywords '("greeting")
                                      :mime-types '("text/x-hello")
                                      :url-schemes '("hello")
                                      :autostart t)
   :services (list (daemon-service) (agent-service))
   :requirements (list (make-requirement :format :deb :name "libc6"
                                         :version ">= 2.31")
                       (make-requirement :format :deb :name "libgtk-3-0")
                       (make-requirement :format :rpm :name "glibc"))
   :hooks (list (make-hook :phase :post-install :shell :sh
                           :script "echo configured")
                (make-hook :phase :post-install :shell :powershell
                           :script "Write-Host configured"))))

(defun amd64 ()
  (make-deb-backend :architecture "amd64"))
