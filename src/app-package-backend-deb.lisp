(in-package #:app-package-backend-deb)

(defun greet (name)
  "A greeting for NAME."
  (check-type name string)
  (format nil "Hello, ~a!" name))
