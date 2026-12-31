(in-package #:app-package-backend-deb)

;;; A .deb is an ar archive of debian-binary, control.tar.gz and data.tar.gz.
;;; No dates are given to WRITE-ARCHIVE-BYTES: its default is fixed, so the same
;;; description gives the same bytes.

(defun md5sums (tree)
  (format nil "~:{~A  ~A~%~}"
          (loop for entry in (tree-files tree)
                for digest = (crypto-protocol:digest (tree-entry-octets entry)
                                                     :algorithm :md5)
                collect (list (format nil "~(~{~2,'0X~}~)" (coerce digest 'list))
                              (tree-entry-path entry)))))

(defun conffiles (application backend tree)
  "The absolute paths of the configuration files, one a line, or NIL."
  (let* ((directory (role-directory backend application :configuration))
         (paths (remove-if-not (lambda (path) (eql 0 (search directory path)))
                               (mapcar #'tree-entry-path (tree-files tree)))))
    (when paths
      (format nil "~{/~A~%~}" paths))))

(defun tarball (entries)
  "A tar.gz of ENTRIES below the root directory ./"
  (compression-protocol:write-archive-bytes
   (cons (list "./" "" :mode #o755) entries) :format :tar.gz))

(defun control-tarball (application backend tree)
  (flet ((script (phase) (maintainer-script application backend phase)))
    (tarball
     (loop for (name text mode)
             in `(("./control" ,(control-text application backend tree) #o644)
                  ("./md5sums" ,(md5sums tree) #o644)
                  ("./conffiles" ,(conffiles application backend tree) #o644)
                  ("./preinst" ,(script :pre-install) #o755)
                  ("./postinst" ,(script :post-install) #o755)
                  ("./prerm" ,(script :pre-remove) #o755)
                  ("./postrm" ,(script :post-remove) #o755))
           when text
             collect (list name text :mode mode)))))

(defun deb-octets (application backend tree)
  (compression-protocol:write-archive-bytes
   (list (list "debian-binary" (format nil "2.0~%"))
         (list "control.tar.gz" (control-tarball application backend tree))
         (list "data.tar.gz"
               (tarball (tree-archive-entries tree :prefix "./"
                                                   :directories t))))
   :format :ar))

;; The protocol's :around method has validated APPLICATION, made
;; OUTPUT-DIRECTORY and settled whether an existing file may be replaced.
(defmethod build-package (application (backend deb-backend)
                          &key output-directory overwrite)
  (declare (ignore overwrite))
  (let* ((tree (stage-application application backend))
         (octets (deb-octets application backend tree))
         (path (merge-pathnames (package-file-name application backend)
                                output-directory)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (write-sequence octets out))
    (make-package-result :path path :application application
                         :backend backend :tree tree)))
