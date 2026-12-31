(defsystem "app-package-backend-deb"
  :version "0.1.0"
  :description "app-package-protocol backend: Debian .deb packages with systemd units, desktop entries and hicolor icons, written without dpkg"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "app-package-protocol" "0.1.0")
               (:version "compression-protocol" "0.17.0")
               (:version "crypto-protocol/digest" "0.12.0"))
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "backend")
               (:file "text")
               (:file "stage")
               (:file "build"))
  :in-order-to ((test-op (test-op "app-package-backend-deb/tests"))))

(defsystem "app-package-backend-deb/tests"
  :depends-on ("app-package-backend-deb"
               "compression-backend-chipz"
               "image-backend-lisp"
               (:version "rove" "0.15.1")
               (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "backend-test")
               (:file "text-test")
               (:file "package-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "Tests failed: ~A" (component-name c)))))
