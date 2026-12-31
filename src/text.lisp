(in-package #:app-package-backend-deb)

;;; The text files of a package. Each function prints its lines in the order of
;;; the file; a line without a value is left out.

;;; Words and values

(defun escape (string escapes)
  "STRING with each character that has an entry in the alist ESCAPES replaced."
  (with-output-to-string (out)
    (loop for char across string
          do (write-string (or (cdr (assoc char escapes)) (string char)) out))))

(defun quote-word (word quote escapes)
  "WORD as given when no format gives its characters a meaning, else escaped and
between QUOTEs."
  (if (and (plusp (length word))
           (every (lambda (char)
                    (or (ascii-alphanumeric-p char) (find char "_@+=:,./-")))
                  word))
      word
      (format nil "~A~A~A" quote (escape word escapes) quote)))

(defun sh-word (word)
  (quote-word word "'" '((#\' . "'\\''"))))

;; A desktop file unescapes a value before it splits Exec into words, so the
;; backslashes that quote a character are themselves doubled.
(defun desktop-word (word)
  (quote-word word "\"" '((#\\ . "\\\\\\\\") (#\" . "\\\\\"") (#\` . "\\\\`")
                          (#\$ . "\\\\$") (#\% . "%%") (#\Newline . "\\n"))))

(defparameter *unit-escapes*
  '((#\\ . "\\\\") (#\" . "\\\"") (#\% . "%%") (#\Newline . "\\n"))
  "What systemd reads specially between double quotes.")

(defun unit-word (word)
  "WORD for ExecStart=, where systemd also expands $."
  (quote-word word "\"" (acons #\$ "$$" *unit-escapes*)))

(defun one-line (string)
  "STRING with line breaks as spaces, for a value that has one line."
  (substitute #\Space #\Newline (remove #\Return string)))

(defun desktop-value (string)
  (escape (one-line string) '((#\\ . "\\\\"))))

(defun desktop-list (strings)
  "STRINGS as a desktop file's list, each one ended by a semicolon."
  (format nil "~{~A;~}"
          (mapcar (lambda (string)
                    (escape (one-line string) '((#\\ . "\\\\") (#\; . "\\;"))))
                  strings)))

;;; What the files say about entry points and directories

(defun invalid (application backend kind subject message)
  "Signal the protocol's error for a description that has nothing to run."
  (error 'invalid-application
         :application application :backend backend
         :problems (list (problem kind subject message))))

(defun command-line (quoter entry-point application backend
                     &optional more-arguments)
  "The command that runs ENTRY-POINT, each word passed through QUOTER."
  (let ((path (or (entry-point-path entry-point application backend)
                  (invalid application backend :missing-executable entry-point
                           (format nil "no :program payload holds the executable ~A"
                                   (entry-point-executable entry-point))))))
    (format nil "~{~A~^ ~}"
            (mapcar quoter (cons (concatenate 'string "/" path)
                                 (append (entry-point-arguments entry-point)
                                         more-arguments))))))

(defun service-program (service application backend)
  "The entry point SERVICE runs."
  (or (find (service-entry-point service) (application-entry-points application)
            :key #'entry-point-name :test #'string=)
      (invalid application backend :unknown-entry-point service
               (format nil "there is no entry point named ~A"
                       (service-entry-point service)))))

(defun unit-file-name (service)
  (format nil "~A.service" (service-name service)))

;;; The desktop entry

(defun desktop-file (application backend)
  "The text of APPLICATION's .desktop file, or NIL when it has no desktop entry."
  (check-type application application)
  (check-type backend deb-backend)
  (let ((entry (application-desktop-entry application)))
    (when entry
      (let* ((program (or (application-primary-entry-point application)
                          (invalid application backend :missing-entry-point
                                   application "there is no entry point")))
             (comment (or (desktop-entry-comment entry)
                          (application-summary application)))
             (types (append (desktop-entry-mime-types entry)
                            (mapcar (lambda (scheme)
                                      (format nil "x-scheme-handler/~A" scheme))
                                    (desktop-entry-url-schemes entry)))))
        (with-output-to-string (out)
          (format out "[Desktop Entry]~%Type=Application~%")
          (format out "Name=~A~%"
                  (desktop-value (or (desktop-entry-name entry)
                                     (application-display-name application))))
          (when comment
            (format out "Comment=~A~%" (desktop-value comment)))
          (format out "Exec=~A~:[~; %U~]~%"
                  (command-line #'desktop-word program application backend)
                  types)
          (when (application-icons application)
            (format out "Icon=~A~%" (application-name application)))
          (format out "Terminal=~:[false~;true~]~%"
                  (eq :console (entry-point-kind program)))
          (loop for (key strings)
                  in `(("Categories" ,(desktop-entry-categories entry))
                       ("Keywords" ,(desktop-entry-keywords entry))
                       ("MimeType" ,types))
                when strings
                  do (format out "~A=~A~%" key (desktop-list strings))))))))

;;; systemd units

(defun after-unit (element)
  "The unit named by an ELEMENT of a service's :after list."
  (cond ((eq :network element) "network-online.target")
        ((keywordp element) (string-downcase element))
        (t element)))

(defun log-file-path (service application)
  "Where SERVICE's log file is, or NIL when it logs to the journal. %L is the
user's log directory."
  (let ((log (service-log service)))
    (when (consp log)
      (format nil "~:[/var/log~;%L~]/~A/~A" (eq :user (service-scope service))
              (application-name application) (second log)))))

(defun systemd-unit (application service backend)
  "The text of the systemd unit file of SERVICE, a service of APPLICATION."
  (check-type application application)
  (check-type service service)
  (check-type backend deb-backend)
  (let ((after (service-after service))
        (delay (service-restart-delay service))
        (role (service-working-directory service))
        (log-file (log-file-path service application)))
    (with-output-to-string (out)
      (format out "[Unit]~%Description=~A~%"
              (escape (one-line (or (service-description service)
                                    (service-name service)))
                      '((#\% . "%%"))))
      (when after
        (format out "After=~{~A~^ ~}~%" (mapcar #'after-unit after)))
      (when (member :network after)
        (format out "Wants=network-online.target~%"))
      (format out "~%[Service]~%Type=simple~%ExecStart=~A~%"
              (command-line #'unit-word
                            (service-program service application backend)
                            application backend (service-arguments service)))
      (format out "Restart=~A~%" (ecase (service-restart service)
                                   (:never "no")
                                   (:on-failure "on-failure")
                                   (:always "always")))
      (when delay
        (format out "RestartSec=~:[~,3F~;~D~]~%" (integerp delay) delay))
      (when (service-user service)
        (format out "User=~A~%" (service-user service)))
      (loop for (name . value) in (service-environment service)
            do (format out "Environment=\"~A=~A\"~%" name
                       (escape value *unit-escapes*)))
      (when role
        (format out "WorkingDirectory=/~A~%"
                (string-right-trim "/" (role-directory backend application role))))
      (when log-file
        (format out "LogsDirectory=~A~%" (application-name application))
        (format out "StandardOutput=append:~A~%StandardError=append:~:*~A~%"
                log-file))
      (format out "~%[Install]~%WantedBy=~:[multi-user~;default~].target~%"
              (eq :user (service-scope service))))))

;;; Maintainer scripts

(defun script-commands (application phase)
  "The systemctl commands of PHASE. User-scope units are left to their users. A
unit that does not stop, or a failing reload, must not keep the package from
being removed."
  (let ((services (remove :system (application-services application)
                          :key #'service-scope :test-not #'eq)))
    (when services
      (ecase phase
        (:pre-install '())
        (:post-install
         (cons "systemctl daemon-reload"
               (loop for service in services
                     when (eq :auto (service-start service))
                       collect (format nil "systemctl enable --now ~A"
                                       (sh-word (unit-file-name service))))))
        (:pre-remove
         (loop for service in services
               collect (format nil "systemctl disable --now ~A || true"
                               (sh-word (unit-file-name service)))))
        (:post-remove '("systemctl daemon-reload || true"))))))

(defun maintainer-script (application backend phase)
  "The text of the script dpkg runs at PHASE (:pre-install, :post-install,
:pre-remove or :post-remove): the generated commands, then the :sh hooks of
APPLICATION. NIL when the phase has nothing to do."
  (check-type application application)
  (check-type backend deb-backend)
  (check-type phase (member :pre-install :post-install
                            :pre-remove :post-remove))
  (let ((commands (script-commands application phase))
        (hooks (remove-if-not (lambda (hook)
                                (and (eq phase (hook-phase hook))
                                     (eq :sh (hook-shell hook))))
                              (application-hooks application))))
    (when (or commands hooks)
      (with-output-to-string (out)
        (format out "#!/bin/sh~%set -e~%")
        (when commands
          (format out "if [ -d /run/systemd/system ]; then~%~{    ~A~%~}fi~%"
                  commands))
        (dolist (hook hooks)
          (write-string (hook-script hook) out)
          (fresh-line out))))))

;;; The control file

(defun tree-files (tree)
  "The file entries of TREE, sorted by path string."
  (sort (remove :file (tree-entries tree) :key #'tree-entry-type :test-not #'eq)
        #'string< :key #'tree-entry-path))

(defun depends (application)
  "The Depends field: the requirements of format :deb, or NIL."
  (let ((requirements (remove :deb (application-requirements application)
                              :key #'requirement-format :test-not #'eq)))
    (when requirements
      (format nil "~{~A~^, ~}"
              (loop for requirement in requirements
                    collect (format nil "~A~@[ (~A)~]"
                                    (requirement-name requirement)
                                    (requirement-version requirement)))))))

(defun write-long-description (text out)
  "TEXT as continuation lines: a space, then the line; an empty line is a dot."
  (with-input-from-string (in (string-trim '(#\Newline #\Return) text))
    (loop for line = (read-line in nil)
          while line
          do (let ((line (string-right-trim '(#\Space #\Tab #\Return) line)))
               (format out " ~:[~A~;.~]~%" (string= "" line) line)))))

(defun control-text (application backend tree)
  "The control file of the package whose staged files are in TREE."
  (with-output-to-string (out)
    (loop for (key value)
            in `(("Package" ,(application-name application))
                 ("Version" ,(application-version application))
                 ("Architecture" ,(backend-architecture backend))
                 ("Maintainer" ,(application-maintainer application))
                 ("Installed-Size"
                  ,(princ-to-string
                    (ceiling (reduce #'+ (tree-files tree)
                                     :key #'tree-entry-size)
                             1024)))
                 ("Depends" ,(depends application))
                 ("Section" ,(deb-backend-section backend))
                 ("Priority" ,(deb-backend-priority backend))
                 ("Homepage" ,(application-homepage application))
                 ("Description" ,(or (application-summary application)
                                     (application-display-name application))))
          when value
            do (format out "~A: ~A~%" key (one-line value)))
    (when (application-description application)
      (write-long-description (application-description application) out))))

(defun control-file (application backend)
  "The text of the package's control file. It stages APPLICATION to know the
installed size."
  (check-type application application)
  (check-type backend deb-backend)
  (control-text application backend (stage-application application backend)))
