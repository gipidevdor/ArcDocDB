;;;; Optional host observations for command and spike records. Git and source checks remain mandatory.
;;; REQ: REQ-VAL-001 REQ-AFF-012
(defun observe-host-field (name &optional numeric (runner #'uiop:run-program))
  "Return the observed value, or :NOT-COLLECTED and a diagnostic on a failed sysctl.
Malformed successful numeric output remains an error. Never use a failed command's stdout."
  (multiple-value-bind (out err code)
      (funcall runner (list "sysctl" "-n" name) :output :string :error-output :string :ignore-error-status t)
    (if (zerop code)
        (let ((value (string-trim '(#\Space #\Newline #\Return #\Tab) out)))
          (values (if numeric (parse-integer value) value) nil))
        (values :not-collected (list :name name :exit-code code :stderr err)))))

(defun evidence-host-fields ()
  "Keep failures of optional system probes visible without losing the entire command record."
  #+darwin
  (let ((errors nil))
    (flet ((field (name &optional numeric)
             (multiple-value-bind (value failure) (observe-host-field name numeric)
               (when failure (push failure errors))
               value)))
      (list :cpu (field "machdep.cpu.brand_string")
            :memory-bytes (field "hw.memsize" t)
            :logical-cpus (field "hw.logicalcpu" t)
            :external-load-status :uncontrolled
            :load-average (field "vm.loadavg")
            :host-probe-errors (nreverse errors))))
  #-darwin
  (list :cpu (machine-version) :memory-bytes :not-collected :logical-cpus :not-collected
        :external-load-status :uncontrolled :load-average :not-collected))
