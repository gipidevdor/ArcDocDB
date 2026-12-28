(defpackage #:arcdocdb.local.server.tests
  (:use #:cl)
  (:local-nicknames (#:l #:arcdocdb.local) (#:e #:arcdocdb.engine))
  (:import-from #:arcdocdb.foundation.tests #:is #:signals)
  (:export #:run))
(in-package #:arcdocdb.local.server.tests)
(defvar *tests* nil)
(defmacro deftest (name &body body)
  `(progn (defun ,name () ,@body) (pushnew ',name *tests*)))
(defun bytes (&rest values)
  (make-array (length values) :element-type '(unsigned-byte 8) :initial-contents values))
(defun id (n) (make-array 16 :element-type '(unsigned-byte 8) :initial-element n))
(defun engine (root &key create observer (index-policy :automatic))
  (e:apri-motore root (id 73) (id 41) :create create :clock (lambda () 10) :observer observer
    :index-capacity 32 :key-arena-bytes 4096 :index-policy index-policy))
(defun request (connection id opcode key document)
  (let* ((buffer (l::local-connection-input connection))
         (end (l::encode-local-request buffer id opcode key document)))
    (l::decode-local-envelope buffer 4 end)))
(defun dispatch (engine connection id opcode &optional key document)
  (let* ((end (l::local-dispatch engine connection (request connection id opcode key document)))
         (envelope (l::decode-local-envelope (l::local-connection-output connection) 4 end)))
    (values (l::envelope-code envelope) envelope)))
(defun decoded-result (connection envelope opcode)
  (l::decode-local-response (l::local-connection-output connection) envelope
    (l::local-connection-space connection) opcode))
(defmacro with-engine ((engine root &rest options) &body body)
  `(arcdocdb.engine.tests::with-root (,root)
     (let ((,engine (engine ,root ,@options)))
       (unwind-protect (progn ,@body) (e:chiudi-motore ,engine)))))

;;; REQ: REQ-IPC-002 REQ-WAL-006 REQ-IDX-001
(deftest test-REQ-IPC-002-dispatch-real-strong-put-get-delete
  (with-engine (engine root :create t)
    (let ((connection (l::make-local-connection :limit 65536)))
      (multiple-value-bind (status envelope) (dispatch engine connection 1 1 (bytes 5) (bytes #x18 #x2a))
        (is (zerop status)) (is (= 1 (decoded-result connection envelope 1))))
      (multiple-value-bind (status envelope) (dispatch engine connection 2 2 (bytes 5))
        (is (zerop status))
        (multiple-value-bind (found document) (decoded-result connection envelope 2)
          (is (eq found :found)) (is (equalp document (bytes #x18 #x2a)))))
      (multiple-value-bind (status envelope) (dispatch engine connection 3 3 (bytes 5))
        (is (zerop status)) (is (= 2 (decoded-result connection envelope 3))))
      (multiple-value-bind (status envelope) (dispatch engine connection 4 2 (bytes 5))
        (is (zerop status))
        (is (equal '(:absent nil) (multiple-value-list (decoded-result connection envelope 2))))))))

;;; REQ: REQ-IPC-002 REQ-LIM-003 REQ-WAL-006
(deftest test-REQ-IPC-002-get-frame-budget-before-admission
  (with-engine (engine root :create t)
    (let ((connection (l::make-local-connection :limit 4096)))
      (is (= 5 (dispatch engine connection 1 2 (bytes 1))))
      (is (eq :ready (e:stato-motore engine)))
      (is (equal '(0 0 0 0) (multiple-value-list (e:frontiere-motore engine)))))))

;;; REQ: REQ-IPC-002 REQ-LIM-003 REQ-WAL-006
(deftest test-REQ-IPC-002-index-busy-never-committed
  ;; Keep the fixed-capacity reference profile for this rejection oracle.
  (with-engine (engine root :create t :index-policy :legacy)
    (let ((connection (l::make-local-connection :limit 65536)))
      (loop for n from 1 to 28 do (is (zerop (dispatch engine connection n 1 (bytes n) (bytes 0)))))
      (let ((originals (arcdocdb.engine.tests::images root)))
        (is (= 2 (dispatch engine connection 29 1 (bytes 29) (bytes 0))))
        (is (eq :ready (e:stato-motore engine)))
        (is (equal '(0 28 0 28) (multiple-value-list (e:frontiere-motore engine))))
        (arcdocdb.engine.tests::check-images root originals)))))

;;; REQ: REQ-IPC-002 REQ-AFF-004 REQ-WAL-006
(deftest test-REQ-IPC-002-post-commit-fault-is-not-busy
  (let ((cause (make-condition 'arcdocdb.conditions:io-fault :reason :local-fi :operation :test)))
    (with-engine (engine root :create t
                         :observer (lambda (engine phase)
                                     (declare (ignore engine))
                                     (when (eq phase :after-commit) (error cause)) nil))
      (let ((connection (l::make-local-connection :limit 65536)) (seen nil))
        (handler-case (dispatch engine connection 1 1 (bytes 1) (bytes 0))
          (arcdocdb.conditions:io-fault (condition) (is (eq cause condition)) (setf seen t)))
        (is seen) (is (eq :faulted (e:stato-motore engine)))))))

;;; REQ: REQ-IPC-002 REQ-REC-001 REQ-AFF-002
(deftest test-REQ-IPC-002-incompatible-recovery-before-checkpoint
  (arcdocdb.engine.tests::with-root (root)
    (let ((engine (engine root :create t)))
      (unwind-protect (e:scrivi-documento engine (bytes 1) (bytes #xff)) (e:chiudi-motore engine)))
    (let ((originals (arcdocdb.engine.tests::images root)))
      (signals arcdocdb.conditions:corruption-detected
        (e:apri-motore root (id 73) (id 41) :clock (lambda () 10)
          :record-validator (l::local-record-validator (arcdocdb.cbor:crea-spazio-cbor))))
      (arcdocdb.engine.tests::check-images root originals))
    (let ((engine (engine root)))
      (unwind-protect (is (eq :ready (e:stato-motore engine))) (e:chiudi-motore engine)))))

;;; REQ: REQ-IPC-002 REQ-AFF-008
(deftest test-REQ-IPC-002-client-owner-and-id-exhaustion
  (let ((client (l::make-local-client :state :ready :next-id 18446744073709551616)) (rejected nil))
    (signals arcdocdb.conditions:resource-exhausted (l:client-ping client))
    (is (eq :ready (l::local-client-state client)))
    (sb-thread:join-thread
     (sb-thread:make-thread
      (lambda ()
        (handler-case (l:close-local client)
          (arcdocdb.conditions:invalid-argument () (setf rejected t))))))
    (is rejected) (l:close-local client) (l:close-local client)
    (signals arcdocdb.conditions:invalid-argument (l:client-ping client))))

(defun run ()
  (dolist (test (reverse *tests*)) (funcall test) (format t "ok    ~A~%" test))
  t)

;;; REQ: REQ-IPC-002 REQ-LIM-003
(deftest test-REQ-IPC-002-deadlines-close-only-expired-slot
  (dolist (state '(:hello :request :response))
    (let ((expired (l::make-local-connection :state state :deadline 30 :idle 30))
          (other (l::make-local-connection :state :request :deadline 99 :idle 99)))
      (is (l::step-local-connection nil expired 30 (lambda () 30)))
      (is (eq :closed (l::local-connection-state expired)))
      (is (eq :request (l::local-connection-state other)))
      (is (= 99 (l::local-connection-idle other))))))

;;; REQ: REQ-IPC-002 REQ-LIM-003
(deftest test-REQ-IPC-002-partial-progress-never-renews-deadline
  (let* ((backend (l::make-native-backend
                    :recv (lambda (fd buffer start count)
                            (declare (ignore fd count)) (setf (aref buffer start) 0) (values 1 0))
                    :send (lambda (fd buffer start count)
                            (declare (ignore fd buffer start count)) (values 1 0))))
         (input (l::make-local-connection :state :request
                                         :idle (l::local-until 0 300) :io-backend backend))
         (output (l::make-local-connection :state :response
                                          :deadline (l::local-until 0 30) :size 10 :io-backend backend)))
    (unwind-protect
         (progn
           (setf (l::local-connection-socket input) (l::native-socket-new)
                 (l::local-connection-socket output) (l::native-socket-new))
           (is (l::step-local-connection nil input 10 (lambda () 10)))
           (let ((deadline (l::local-connection-deadline input)))
             (is (= deadline (l::local-until 10 30)))
             (is (l::step-local-connection nil input 20 (lambda () 20)))
             (is (= deadline (l::local-connection-deadline input)))
             (is (= 2 (l::local-connection-received input)))
             (is (l::step-local-connection nil input deadline (lambda () deadline)))
             (is (eq :closed (l::local-connection-state input))))
           (let ((deadline (l::local-connection-deadline output)))
             (is (l::step-local-connection nil output 10 (lambda () 10)))
             (is (l::step-local-connection nil output 20 (lambda () 20)))
             (is (= 2 (l::local-connection-written output)))
             (is (= deadline (l::local-connection-deadline output)))
             (is (l::step-local-connection nil output deadline (lambda () deadline)))
             (is (eq :closed (l::local-connection-state output)))))
      (l::close-local-connection input) (l::close-local-connection output))))

;;; REQ: REQ-IPC-001 REQ-IDX-010 REQ-AFF-008
(deftest test-REQ-IPC-001-discovery-cli-domains-and-default-profile
  (dolist (args '(nil ("--version" "1") ("--version" "2") ("--create")))
    (is (null (third (multiple-value-list (l::server-cli-options args))))))
  (dolist (args '(("--discover-index") ("--version" "1" "--discover-index")
                  ("--discover-index" "--version" "2")))
    (multiple-value-bind (create version option) (l::server-cli-options args)
      (is (null create)) (is (member version '(1 2)))
      (is (typep option 'e:opzione-scoperta-indice))
      (is (= 4096 (e::opzione-scoperta-indice-names option)))))
  (dolist (args '(("--discover-index" "--discover-index")
                  ("--create" "--discover-index") ("--discover-index" "--create")
                  ("--discover-index" "1") ("--discover-index" "--version")
                  ("--discover-index" "--version" "3")))
    (signals arcdocdb.conditions:invalid-argument (l::server-cli-options args))))

;;; REQ: REQ-IPC-001 REQ-IDX-010 REQ-AFF-008
(deftest test-REQ-IPC-001-discovery-rejected-before-clock-or-namespace
  (dolist (value '(t 1 "image"))
    (signals arcdocdb.conditions:invalid-argument
      (l:serve-local "/missing" (id 73) (id 41) "/missing/socket"
        :index-discovery value :clock (lambda () (error "Clock reached")))))
  (signals arcdocdb.conditions:invalid-argument
    (l:serve-local "/missing" (id 73) (id 41) "/missing/socket" :create t
      :index-discovery (e:crea-opzione-scoperta-indice)
      :clock (lambda () (error "Clock reached")))))

;;; REQ: REQ-IPC-002 REQ-LIM-003
(deftest test-REQ-IPC-002-readiness-deadline-ceil-cap-and-all-slot-interests
  (is (zerop (l::local-wait-milliseconds 10 10)))
  (is (zerop (l::local-wait-milliseconds 11 10)))
  (is (= 1 (l::local-wait-milliseconds 0 1)))
  (is (= 100 (l::local-wait-milliseconds 0 internal-time-units-per-second)))
  (let* ((now internal-time-units-per-second) (earliest (+ now (floor internal-time-units-per-second 500)))
         (connections (make-array 8)) (observed nil) (expected-ms 2)
         (backend (l::make-native-backend :control
                    (lambda (op args)
                      (is (eq :poll op))
                      (destructuring-bind (buffer count ms) args
                        (is (= count 9)) (is (= ms expected-ms))
                        (is (= 0 (arcdocdb.binary:leggi-u32 buffer 0)))
                        (is (= 1 (arcdocdb.binary:leggi-u16 buffer 4)))
                        (loop for slot from 1 to 8 for state across connections do
                          (let ((fd (arcdocdb.binary:leggi-u32 buffer (* slot 8)))
                                (flags (arcdocdb.binary:leggi-u16 buffer (+ 4 (* slot 8)))))
                            (if (eq :closed (l::local-connection-state state))
                                (is (= fd #xffffffff)) (is (= fd slot)))
                            (is (= flags (case (l::local-connection-state state)
                                           (:closed 0) ((:response :welcome) 4) (otherwise 1)))))))
                      (setf observed t) (values 0 0))))
         (listener (l::%make-native-listener "/fake" nil nil nil)))
    (loop for i below 8 for state in '(:hello :request :request :welcome :response :closed :request :hello) do
      (setf (svref connections i) (l::make-local-connection :state state :socket (1+ i)
                                  :idle (+ now internal-time-units-per-second)
                                  :deadline (+ now internal-time-units-per-second))))
    (setf (l::native-listener-fd listener) 0
          (l::local-connection-deadline (svref connections 1)) 0
          (l::local-connection-frame-started (svref connections 2)) t
          (l::local-connection-deadline (svref connections 2)) earliest)
    (l::wait-local-server listener connections (l::make-local-waiter 9 backend) now)
    (is observed)
    (setf expected-ms 1 (l::local-connection-deadline (svref connections 0)) (+ now 1))
    (l::wait-local-server listener connections (l::make-local-waiter 9 backend) now)
    (setf expected-ms 0 (l::local-connection-deadline (svref connections 0)) now)
    (l::wait-local-server listener connections (l::make-local-waiter 9 backend) now)))

;;; REQ: REQ-IPC-002 REQ-AFF-004 REQ-LIM-003
(deftest test-REQ-IPC-002-client-readiness-partial-eintr-and-absolute-deadline
  (dolist (direction '(:input :output))
    (let ((calls 0) (polls 0) (starts nil))
      (let* ((transfer (lambda (fd buffer start count)
                         (declare (ignore buffer count)) (is (= fd 0)) (push start starts) (incf calls)
                         (case calls (1 (values -1 sb-posix:eintr)) (2 (values 2 0))
                           (3 (values -1 sb-posix:eagain)) (otherwise (values 2 0)))))
             (backend (l::make-native-backend :recv transfer :send transfer :control
                        (lambda (op args)
                          (is (eq op :poll)) (incf polls)
                          (destructuring-bind (buffer n ms) args
                            (is (= n 1)) (is (= ms 100))
                            (is (= (if (eq direction :input) 1 4) (arcdocdb.binary:leggi-u16 buffer 4)))
                            (if (= polls 1) (values -1 sb-posix:eintr)
                                (progn (arcdocdb.binary:scrivi-u16 buffer 6 (if (eq direction :input) 1 4))
                                       (values 1 0)))))))
             (client (l::make-local-client :socket 0 :io-backend backend :clock (lambda () 0)
                       :waiter (l::make-local-waiter 1 backend))))
        (is (= 4 (l::transfer-local-client client (bytes 0 0 0 0) 0 4 direction internal-time-units-per-second)))
        (is (= polls 2)) (is (equal '(0 0 2 2) (reverse starts))))))
  (let* ((calls 0) (times '(0 10))
         (backend (l::make-native-backend :recv
                    (lambda (fd buffer start count) (declare (ignore fd buffer start count))
                      (incf calls) (values -1 sb-posix:eagain))
                    :control (lambda (&rest args) (declare (ignore args)) (error "Poll after deadline"))))
         (client (l::make-local-client :socket 0 :io-backend backend :clock (lambda () (pop times))
                   :waiter (l::make-local-waiter 1 backend))))
    (signals l:protocol-error (l::transfer-local-client client (bytes 0) 0 1 :input 10))
    (is (= calls 1))))

;;; REQ: REQ-IPC-002 REQ-IDX-013 REQ-WAL-006
(deftest test-REQ-IDX-013-local-dispatch-grows-automatically-before-strong-ACK
  (with-engine (engine root :create t)
    (let ((connection (l::make-local-connection :limit 65536)))
      (loop for n from 1 to 90 do
        (multiple-value-bind (status envelope) (dispatch engine connection n 1 (bytes n) (bytes 0))
          (is (zerop status)) (is (= n (decoded-result connection envelope 1)))))
      (is (eq :resident (e:modo-indice-motore engine)))
      (is (equal '(0 90 0 90) (multiple-value-list (e:frontiere-motore engine))))
      (multiple-value-bind (status envelope) (dispatch engine connection 91 2 (bytes 90))
        (is (zerop status))
        (multiple-value-bind (found document) (decoded-result connection envelope 2)
          (is (eq :found found)) (is (equalp (bytes 0) document)))))))

;;; REQ: REQ-IPC-001 REQ-IDX-013 REQ-LIM-003
(deftest test-REQ-IDX-013-local-index-budget-cli-validation
  (dolist (args '(("--index-budget" "3400000")
                  ("--create" "--index-budget" "3400000" "--version" "1")
                  ("--version" "2" "--index-budget" "3400000" "--create")))
    (let ((policy (fourth (multiple-value-list (l::server-cli-options args)))))
      (is (typep policy 'e:politica-indice-automatico))
      (is (= 3400000 (e::politica-indice-automatico-budget policy)))))
  (is (eq :automatic (fourth (multiple-value-list (l::server-cli-options nil)))))
  (is (eq :legacy (fourth (multiple-value-list (l::server-cli-options '("--discover-index"))))))
  (dolist (text '("" "-1" "+3400000" " 3400000" "3400000 " "2.4e6" "#.(exit)" "0"
                  "99999999999999999999999999999999" "3400000x" "9999999999999999999"))
    (signals arcdocdb.conditions:invalid-argument (l::server-cli-options (list "--index-budget" text))))
  (signals arcdocdb.conditions:resource-exhausted (l::server-cli-options '("--index-budget" "1")))
  (dolist (args '(("--index-budget") ("--index-budget" "3400000" "--index-budget" "3400000")
                  ("--discover-index" "--index-budget" "3400000")
                  ("--index-budget" "3400000" "--discover-index")))
    (signals arcdocdb.conditions:invalid-argument (l::server-cli-options args))))

;;; REQ: REQ-IPC-001 REQ-IDX-013 REQ-AFF-008
(deftest test-REQ-IDX-013-local-index-policy-before-resources
  (dolist (policy '(nil t 1 "automatic" :paged))
    (signals arcdocdb.conditions:invalid-argument
      (l:serve-local "/missing" (id 73) (id 41) "/missing/socket" :index-policy policy
        :clock (lambda () (error "Clock reached")))))
  (dolist (policy (list :automatic (e:crea-politica-indice-automatico)))
    (signals arcdocdb.conditions:invalid-argument
      (l:serve-local "/missing" (id 73) (id 41) "/missing/socket" :index-policy policy
        :index-discovery (e:crea-opzione-scoperta-indice)
        :clock (lambda () (error "Clock reached"))))))

;;; REQ: REQ-IPC-001 REQ-CCH-001 REQ-LIM-003
(deftest test-REQ-CCH-001-local-record-cache-cli-and-early-validation
  (is (zerop (fifth (multiple-value-list (l::server-cli-options nil)))))
  (dolist (args '(("--record-cache-budget" "0")
                  ("--create" "--record-cache-budget" "1048576" "--version" "1" "--index-budget" "3400000")
                  ("--record-cache-budget" "1048576" "--discover-index")))
    (is (member (fifth (multiple-value-list (l::server-cli-options args))) '(0 1048576))))
  (dolist (args '(("--record-cache-budget") ("--record-cache-budget" "0" "--record-cache-budget" "0")
                  ("--record-cache-budget" "-1") ("--record-cache-budget" "+1")
                  ("--record-cache-budget" "1073741825") ("--record-cache-budget" "#.(exit)")
                  ("--record-cache-budget" "1x") ("--record-cache-budget" "")))
    (signals arcdocdb.conditions:invalid-argument (l::server-cli-options args)))
  (dolist (budget '(nil t -1 "1048576" 1073741825))
    (signals arcdocdb.conditions:invalid-argument
      (l:serve-local "/missing" (id 73) (id 41) "/missing/socket" :record-cache-budget budget
        :clock (lambda () (error "Clock reached"))) :engine-record-cache-budget)))

;;; REQ: REQ-IPC-002 REQ-CCH-002 REQ-WAL-006
(deftest test-REQ-CCH-002-local-dispatch-verified-cache-hit-and-fallback
  (arcdocdb.engine.tests::with-root (root)
    (let ((engine (e:apri-motore root (id 73) (id 41) :create t :clock (lambda () 10)
                    :record-cache-budget 1048576)))
      (unwind-protect
           (let ((connection (l::make-local-connection :limit 65536)))
             (is (zerop (dispatch engine connection 1 1 (bytes 1) (bytes #x18 #x2a))))
             (loop for n from 2 to 3 do
               (multiple-value-bind (status envelope) (dispatch engine connection n 2 (bytes 1))
                 (is (zerop status))
                 (multiple-value-bind (found document) (decoded-result connection envelope 2)
                   (is (eq :found found)) (is (equalp document (bytes #x18 #x2a))))))
             (is (= 1 (getf (e:statistiche-cache-motore engine) :hits)))
             (arcdocdb.engine.tests::cache-bit-flip engine)
             (is (zerop (dispatch engine connection 4 2 (bytes 1))))
             (is (= 1 (getf (e:statistiche-cache-motore engine) :verify-failed)))
             (is (equal '(0 1 0 1) (multiple-value-list (e:frontiere-motore engine)))))
        (e:chiudi-motore engine)))))

(defun group-pending (id opcode &optional (key (bytes 1)) (document (when (= opcode 1) (bytes 0))))
  (let ((connection (l::make-local-connection :limit 65536 :state :pending :deadline 100)))
    (setf (l::local-connection-pending connection) (request connection id opcode key document)
          (l::local-connection-last-id connection) id) connection))
(defun group-response (connection opcode)
  (is (eq :response (l::local-connection-state connection)))
  (let ((envelope (l::decode-local-envelope (l::local-connection-output connection) 4 (l::local-connection-size connection))))
    (is (zerop (l::envelope-code envelope))) (decoded-result connection envelope opcode)))

;;; REQ: REQ-IPC-002 REQ-WAL-006 REQ-AFF-004
(deftest test-REQ-WAL-006-single-write-encoder-failure-never-returns-busy
  (dolist (opcode '(1 3))
    (with-engine (engine root :create t)
      (let ((writer (group-pending 1 opcode)) (queue (l::make-local-write-queue))
            (original (symbol-function 'l:encode-local-response)) (calls 0) (caught nil)
            (cause (make-condition 'arcdocdb.conditions:resource-exhausted :reason :local-ack-fi)))
        (unwind-protect
             (progn
               (setf (symbol-function 'l:encode-local-response)
                     (lambda (out id status &rest arguments)
                       (incf calls)
                       (when (zerop status) (error cause))
                       (apply original out id status arguments)))
               (handler-case (l::dispatch-local-ready engine (vector writer) (lambda () 10) queue)
                 (arcdocdb.conditions:resource-exhausted (seen) (is (eq seen cause)) (setf caught t)))
               (is caught) (is (= 1 calls))
               (is (eq :pending (l::local-connection-state writer)))
               (is (zerop (l::local-write-queue-count queue)))
               (arcdocdb.engine.tests::check-frontier engine 1))
          (setf (symbol-function 'l:encode-local-response) original))))))

;;; REQ: REQ-IPC-002 REQ-WAL-002 REQ-WAL-006
(deftest test-REQ-WAL-002-local-ready-writes-share-one-flush-and-clear-queue
  (with-engine (engine root :create t)
    (let ((connections (make-array 8)) (queue (l::make-local-write-queue)) (flushes 0)
          (original (symbol-function 'arcdocdb.io:durable-flush)))
      (dotimes (i 8) (setf (svref connections i) (group-pending (1+ i) 1 (bytes i))))
      (unwind-protect
           (progn (setf (symbol-function 'arcdocdb.io:durable-flush) (lambda (file) (incf flushes) (funcall original file)))
             (l::dispatch-local-ready engine connections (lambda () 10) queue) (is (= 1 flushes)))
        (setf (symbol-function 'arcdocdb.io:durable-flush) original))
      (dotimes (i 8) (is (= (1+ i) (group-response (svref connections i) 1))))
      (is (zerop (l::local-write-queue-count queue))) (is (every #'null (l::local-write-queue-operations queue)))
      (is (every #'null (l::local-write-queue-connections queue))))))

;;; REQ: REQ-IPC-002 REQ-WAL-006 REQ-IDX-001
(deftest test-REQ-IPC-002-local-ready-GET-order-is-a-write-barrier
  (with-engine (engine root :create t)
    (let* ((connections (vector (group-pending 1 1) (group-pending 2 2) (group-pending 3 3) (group-pending 4 2)))
           (queue (l::make-local-write-queue)))
      (l::dispatch-local-ready engine connections (lambda () 10) queue)
      (is (= 1 (group-response (svref connections 0) 1)))
      (multiple-value-bind (status doc) (group-response (svref connections 1) 2)
        (is (eq :found status)) (is (equalp (bytes 0) doc)))
      (is (= 2 (group-response (svref connections 2) 3)))
      (is (equal '(:absent nil) (multiple-value-list (group-response (svref connections 3) 2)))))))

;;; REQ: REQ-IPC-002 REQ-LIM-003 REQ-WAL-006
(deftest test-REQ-IPC-002-local-group-refusal-splits-only-before-admission
  (arcdocdb.engine.tests::with-root (root)
    (let ((engine (e:apri-motore root (id 73) (id 41) :create t :clock (lambda () 10) :max-records 1)))
      (unwind-protect
           (let ((connections (vector (group-pending 1 1 (bytes 1)) (group-pending 2 1 (bytes 2)))))
             (l::dispatch-local-ready engine connections (lambda () 10) (l::make-local-write-queue))
             (is (= 1 (group-response (svref connections 0) 1))) (is (= 2 (group-response (svref connections 1) 1)))
             (is (eq :ready (e:stato-motore engine))))
        (e:chiudi-motore engine)))))

;;; REQ: REQ-IPC-002 REQ-LIM-003 REQ-WAL-006
(deftest test-REQ-IPC-002-local-pending-deadline-before-group-admission
  (with-engine (engine root :create t)
    (let ((connection (group-pending 1 1)) (queue (l::make-local-write-queue)))
      (setf (l::local-connection-deadline connection) 5)
      (l::dispatch-local-pending engine connection queue (lambda () 0))
      (is (= 1 (l::local-write-queue-count queue)))
      (l::flush-local-write-queue engine queue (lambda () 10))
      (is (eq :closed (l::local-connection-state connection)))
      (is (equal '(0 0 0 0) (multiple-value-list (e:frontiere-motore engine))))))
  (dolist (limit '(nil 0 9 "8"))
    (signals arcdocdb.conditions:invalid-argument
      (l:serve-local "/missing" (id 73) (id 41) "/missing/socket" :max-write-group limit
        :clock (lambda () (error "Clock reached"))))))

;;; REQ: REQ-IPC-002 REQ-AFF-004 REQ-WAL-006
(deftest test-REQ-WAL-006-local-group-admitted-fault-never-retries-or-responds
  (let ((armed nil) (calls 0) (cause (make-condition 'arcdocdb.conditions:io-fault :reason :local-group-fi :operation :test)))
    (with-engine (engine root :create t :observer (lambda (handle phase) (declare (ignore handle))
             (when (and armed (eq phase :after-flush)) (incf calls) (error cause)) nil))
      (let ((connections (vector (group-pending 1 1) (group-pending 2 1))) (queue (l::make-local-write-queue)) (caught nil))
        (setf armed t)
        (handler-case (l::dispatch-local-ready engine connections (lambda () 10) queue)
          (arcdocdb.conditions:io-fault (condition) (is (eq cause condition)) (setf caught t)))
        (is caught) (is (= 1 calls)) (is (eq :faulted (e:stato-motore engine)))
        (is (every (lambda (conn) (eq :pending (l::local-connection-state conn))) connections))
        (is (zerop (l::local-write-queue-count queue))) (is (every #'null (l::local-write-queue-operations queue)))))))
