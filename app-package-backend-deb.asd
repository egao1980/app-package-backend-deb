(defsystem "app-package-backend-deb"
  :version "0.1.0"
  :description "app-package-protocol backend: Debian .deb packages with systemd units, desktop entries and hicolor icons, written without dpkg"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ()
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "app-package-backend-deb"))
  :in-order-to ((test-op (test-op "app-package-backend-deb/tests"))))

(defsystem "app-package-backend-deb/tests"
  :depends-on ("app-package-backend-deb" "rove")
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "main"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "Tests failed: ~A" (component-name c)))))
