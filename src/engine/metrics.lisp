;;; OWNER: one M1 handle and its serial actor. Only immutable snapshots leave the owner.
;;; SHARED: no shared counters, publication, worker coordination or clock state (INV-P6).
(in-package #:arcdocdb.engine)
(declaim (optimize (safety 3) (speed 2) (debug 2)))

;;; REQ: REQ-OBS-001 REQ-OBS-002 REQ-CON-002
(declaim (ftype (function (motore function index) index) read-metric-clock))
(defun read-metric-clock (engine clock previous)
  "Pre: owner, trusted nonblocking clock without nonlocal transfers. Post: bounded monotonic tick.
Hold BUSY even outside requests. Restore the original guard on every exit. INVALID-ARGUMENT for a bad tick."
  (let ((busy (motore-busy engine)))
    (unwind-protect
         (progn
           (setf (motore-busy engine) t)
           (let ((tick (funcall clock)))
             (unless (and (typep tick '(integer 0 #.m:+massima-latenza+)) (>= tick previous))
               (error 'invalid-argument :reason :engine-metrics-clock))
             tick))
      (setf (motore-busy engine) busy))))

;;; REQ: REQ-OBS-001 REQ-OBS-002 REQ-AFF-008
(declaim (ftype (function (motore &key (:clock t) (:worker t) (:configuration t))
                         (member :enabled :disabled)) configura-metriche-motore))
(defun configura-metriche-motore (engine &key (clock #'get-internal-real-time clock-p) (worker 0)
                                        (configuration (m:crea-configurazione-istogramma
                                                        :unita :tick :tick-al-secondo internal-time-units-per-second
                                                        :massimo (* 60 internal-time-units-per-second))))
  "Pre: READY owner outside a request. CLOCK is trusted, nonblocking, nonreentrant and monotonic
in CONFIGURATION units, with no nonlocal transfers. NIL disables observation. The default internal
real-time clock requires its native tick scale even when given a custom configuration.
Post: fresh private window or disabled. Invalid configuration or initial clock error leaves the old window intact."
  (esigi-motore-pronto engine)
  (unless (and (typep clock '(or null function)) (typep worker '(integer 0 #.m:+massimi-campioni+))
               (typep configuration 'm:configurazione-istogramma))
    (error 'invalid-argument :reason :engine-metrics-configuration))
  (when (and (or (not clock-p) (eq clock #'get-internal-real-time))
             (/= internal-time-units-per-second (m:configurazione-istogramma-tick-al-secondo configuration)))
    (error 'invalid-argument :reason :engine-metrics-clock-scale))
  (setf (motore-metrics engine)
        (when clock
          (let ((id 0) (start (read-metric-clock engine clock 0)))
            (loop for byte across (motore-series-id engine) do (setf id (logior (ash id 8) byte)))
            (%make-engine-metrics clock (m:crea-metriche-serie id worker start configuration) start))))
  (if clock :enabled :disabled))

;;; REQ: REQ-OBS-001 REQ-OBS-002 REQ-AFF-004
(declaim (ftype (function (motore engine-metrics) (or null index)) engine-metric-tick))
(defun engine-metric-tick (engine metrics)
  "Pre: owner, installed window. Post: validated tick or NIL. Preserve the first clock error for capture.
No diagnostic retry, fabricated elapsed time, change of engine health or replacement of a request error."
  (unless (engine-metrics-failure metrics)
    (handler-case
        (setf (engine-metrics-last-tick metrics)
              (read-metric-clock engine (engine-metrics-clock metrics) (engine-metrics-last-tick metrics)))
      (error (cause) (setf (engine-metrics-failure metrics) cause) nil))))

;;; REQ: REQ-OBS-001 REQ-OBS-002 REQ-AFF-004
(declaim (ftype (function (motore &key (:reset t))
                         (values (or null m:istantanea-metriche) (member :ok :disabled :faulted)
                                 (or null error) &optional)) istantanea-metriche-motore))
(defun istantanea-metriche-motore (engine &key (reset nil))
  "Pre: idle READY or FAULTED owner. Post: immutable capture, :OK, NIL or NIL, :DISABLED/:FAULTED, diagnostic.
RESET starts an empty window at the same cut after copying. INVALID-ARGUMENT for an invalid state,
a nonboolean flag or a reset without a strictly newer tick. Failed capture never discards counters."
  (esigi-owner-motore engine)
  (unless (and (member (motore-state engine) '(:ready :faulted)) (not (motore-busy engine)) (typep reset 'boolean))
    (error 'invalid-argument :reason :engine-metrics-capture))
  (let* ((metrics (motore-metrics engine))
         (end (when metrics (engine-metric-tick engine metrics))))
    (cond
      ((null metrics) (values nil :disabled nil))
      ((null end) (values nil :faulted (engine-metrics-failure metrics)))
      (t (let* ((partition (engine-metrics-partition metrics)) (snapshot (m:istantanea-metriche partition end)))
           (when reset (m:azzera-metriche-serie partition end))
           (values snapshot :ok nil))))))

;;; REQ: REQ-OBS-001 REQ-OBS-002 REQ-AFF-004
(declaim (ftype (function (engine-metrics keyword &optional index index) null) record-engine-event))
(defun record-engine-event (metrics kind &optional (amount 0) (records 0))
  "Pre: owner at a completed event boundary. Post: recorded or sticky saturation in the partition.
On a diagnostic error retain the cause and stop this window. No database operation is in the handler."
  (unless (engine-metrics-failure metrics)
    (let ((partition (engine-metrics-partition metrics)))
      (handler-case
          (let ((status (case kind
                          ((:ok :errore) (m:registra-richiesta partition amount kind))
                          ((:hit :miss :errore-verifica) (m:registra-cache partition kind))
                          (:append (m:registra-append-wal partition amount))
                          (:flush (m:registra-flush-wal partition amount records))
                          (otherwise (error 'invariant-violation :reason :engine-metrics-kind)))))
            (unless (member status '(:recorded :above-range :saturated))
              (error 'invariant-violation :reason :engine-metrics-result)))
        (error (cause) (setf (engine-metrics-failure metrics) cause)))))
  nil)

;;; REQ: REQ-OBS-001 REQ-OBS-002 REQ-AFF-004
(declaim (ftype (function (motore engine-metrics index keyword &optional index) null) finish-engine-interval))
(defun finish-engine-interval (engine metrics start kind &optional (records 0))
  "Pre: owner, valid start. Post: one elapsed event or a retained clock fault. Never estimate a missing sample."
  (let ((end (engine-metric-tick engine metrics)))
    (when end (record-engine-event metrics kind (- end start) records)))
  nil)

;;; REQ: REQ-OBS-001 REQ-CON-002 REQ-AFF-004
(defmacro with-engine-request (engine &body body)
  "Pre: public data request, one outer scope per call. Post: check admission once before observation.
Preserve all values and exits. Invalid owners and reentry never reach the clock. No timing when disabled."
  (let ((handle (gensym)) (metrics (gensym)) (start (gensym)) (done (gensym)) (run (gensym)))
    `(let ((,handle ,engine))
       (esigi-motore-pronto ,handle)
       (flet ((,run () ,@body))
         (let* ((,metrics (motore-metrics ,handle))
                (,start (when ,metrics (engine-metric-tick ,handle ,metrics))))
           (if ,start
               (let ((,done nil))
                 (unwind-protect
                      (multiple-value-prog1 (,run) (setf ,done t))
                   (finish-engine-interval ,handle ,metrics ,start (if ,done :ok :errore))))
               (,run)))))))
