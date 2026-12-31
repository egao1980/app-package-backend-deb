(in-package #:app-package-backend-deb/tests)

(deftest greet-test
  (ok (string= "Hello, Ada!" (greet "Ada")))
  (ok (signals (greet 42) 'type-error)))
