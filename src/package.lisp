(defpackage #:app-package-backend-deb
  (:use #:cl #:app-package-protocol)
  (:export #:deb-backend #:make-deb-backend
           #:deb-backend-section #:deb-backend-priority
           ;; the text files of a package, as strings
           #:control-file #:desktop-file #:systemd-unit #:maintainer-script))
