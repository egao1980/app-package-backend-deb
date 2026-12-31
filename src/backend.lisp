(in-package #:app-package-backend-deb)

(defclass deb-backend (package-backend)
  ((section :initarg :section :initform "utils" :reader deb-backend-section
            :documentation "The control file's Section.")
   (priority :initarg :priority :initform "optional"
             :reader deb-backend-priority
             :documentation "The control file's Priority."))
  (:documentation "Writes Debian packages. See MAKE-DEB-BACKEND."))

(defun make-deb-backend (&key architecture (section "utils")
                           (priority "optional"))
  "A backend that writes .deb packages for ARCHITECTURE, a Debian architecture
name such as \"amd64\" (NIL: this machine's). SECTION and PRIORITY are the fields
of the control file."
  (check-type architecture (or null string))
  (check-type section string)
  (check-type priority string)
  (apply #'make-instance 'deb-backend :section section :priority priority
         (when architecture (list :architecture architecture))))

(defmethod backend-format ((backend deb-backend)) :deb)

(defmethod backend-os ((backend deb-backend)) :linux)

(defmethod backend-capabilities ((backend deb-backend))
  (list :console-entry-point :gui-entry-point :commands-on-path :icons
        :desktop-entry :file-associations :url-schemes :autostart
        :service-system-scope :service-user-scope :service-restart
        :service-restart-delay :service-user-account :service-environment
        :service-working-directory :service-dependencies :service-log-file
        :os-requirements :install-hooks))

(defmethod role-directory ((backend deb-backend) application role)
  (format nil (ecase role
                ((:program :helper) "usr/lib/~A/")
                (:library "usr/lib/~A/lib/")
                (:resource "usr/share/~A/")
                ((:documentation :license) "usr/share/doc/~A/")
                (:configuration "etc/~A/")
                (:data "var/lib/~A/"))
          (application-name application)))

(defmethod package-file-name (application (backend deb-backend))
  (format nil "~A_~A_~A.deb" (application-name application)
          (application-version application) (backend-architecture backend)))

;;; Problems

(defun problem (kind subject message)
  (make-condition 'application-problem :kind kind :subject subject
                                       :message message))

(defun ascii-alphanumeric-p (char)
  (and (alphanumericp char) (< (char-code char) 128)))

(defun debian-version-p (version)
  "True when VERSION starts with a digit and has only the characters Debian
allows in a version."
  (and (plusp (length version))
       (char<= #\0 (char version 0) #\9)
       (every (lambda (char)
                (or (ascii-alphanumeric-p char) (find char ".+~:-")))
              version)))

;; Only BACKEND is specialised, so the protocol's own problems come first.
(defmethod application-problems append (application (backend deb-backend))
  (append
   (unless (application-maintainer application)
     (list (problem :missing-maintainer application
                    "a .deb needs a maintainer, \"Name <address>\"")))
   (unless (application-summary application)
     (list (problem :missing-summary application "a .deb needs a summary")))
   (unless (debian-version-p (application-version application))
     (list (problem :bad-version application
                    "a Debian version starts with a digit and has only letters, digits and . + ~ : -")))))
