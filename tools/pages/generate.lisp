(in-package #:arcdocdb.pages)

(defun segment-diagram ()
  "The three surfaces share a projection. Only the active segment has free space."
  (with-output-to-string (out)
    (write-string "<svg class=\"segments\" viewBox=\"0 0 344 206\" role=\"img\" aria-labelledby=\"segments-title segments-description\">
<title id=\"segments-title\">Segments in one Serie</title>
<desc id=\"segments-description\">The writer appends records to one active segment. The closed segments below it are immutable.</desc>" out)
    (dolist (offset '(76 38 0))
      (format out "<g transform=\"translate(0 ~D)\">
<path class=\"edge\" d=\"M10 58v5q0 4 8 8l93 44q13 6 26 0l93-44q8-4 8-8v-5\"/>
<path class=\"surface~:[~; active~]\" d=\"M18 52l93-44q13-6 26 0l93 44q16 7 0 14l-93 44q-13 6-26 0L18 66q-16-7 0-14Z\"/>"
              offset (zerop offset))
      (when (zerop offset)
        (write-string "<g transform=\"matrix(1 -.473 1 .473 43 59)\" stroke-linecap=\"round\" stroke-width=\"6\">
<path class=\"records\" d=\"M8 16h65M8 33h65M8 50h65M8 67h65\"/>
<path class=\"active-record\" d=\"M8 67h36\"/></g>" out))
      (write-string "</g>" out))
    (write-string "<g class=\"leaders\"><path d=\"M213 40l23-12h43M217 121l19 9h43\"/>
<circle cx=\"213\" cy=\"40\" r=\"2\"/><circle cx=\"217\" cy=\"121\" r=\"2\"/></g>
<text x=\"289\" y=\"32\">Active</text><text x=\"289\" y=\"134\">Closed</text></svg>" out)))

(defparameter *reading-paths*
  '(("Use ArcDocDB"
     ("docs/implementazione/README.md" "Capabilities and limits")
     ("docs/implementazione/production-unix-m1.md" "Server and client")
     ("docs/lisp-api.md" "Common Lisp API")
     ("api/index.html" "Code reference"))
    ("Design"
     ("docs/architettura.md" "Architecture")
     ("docs/formati-su-disco.md" "On-disk formats")
     ("docs/adr/README.md" "Decisions")
     ("docs/specifica/specifica-originale.md" "Original specification"))
    ("Verification"
     ("docs/affidabilita/README.md" "Reliability")
     ("docs/invarianti.md" "Invariants")
     ("docs/tracciabilita/README.md" "Traceability")
     ("docs/valutazione/README.md" "Evaluation"))
    ("Project"
     ("docs/roadmap.md" "Roadmap")
     ("CHANGELOG.md" "Changelog")
     ("CONTRIBUTING.md" "Contributing")
     ("SECURITY.md" "Security"))))

(defun home-content ()
  (with-output-to-string (out)
    (format out "<div class=\"intro\"><div><h1>ArcDocDB</h1>
<p class=\"lead\">An append-only document database written in Common Lisp.</p>
<p class=\"phase\">M1 · In development</p></div>~A</div>" (segment-diagram))
    (format out "<section class=\"quick-start\"><div><h2>Quick start</h2>
<p>Write a document, restart the service and read it back over a local Unix socket.</p>
~A</div>
<div><div class=\"example\"><pre><code>git clone https://github.com/~A.git~%cd ~A~%make docs-examples</code></pre>
<button type=\"button\" class=\"copy-code\" hidden aria-label=\"Copy commands\" title=\"Copy commands\"><svg width=\"17\" height=\"17\" viewBox=\"0 0 20 20\" aria-hidden=\"true\"><rect x=\"7\" y=\"7\" width=\"10\" height=\"11\" rx=\"2\"/><path d=\"M4 13a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h6a2 2 0 0 1 2 2\"/></svg></button>
<span class=\"copy-status\" role=\"status\"></span></div>
<p class=\"requirements\">~A · Linux x86-64 or macOS ARM64</p></div></section>"
            (page-link "docs/lisp-api.md" "Walk through the example →")
            (h *repository*) (h (second (uiop:split-string *repository* :separator '(#\/))))
            (page-link "CONTRIBUTING.md" "SBCL 2.6.9 and make"))
    (format out "<nav class=\"reading\" aria-labelledby=\"reading-heading\"><div class=\"section-heading\"><h2 id=\"reading-heading\">Documentation</h2>
<a href=\"~A\">All ~:D pages <span aria-hidden=\"true\">→</span></a></div>
<div class=\"paths\">" (h (relative-url "library.html")) (count-if #'content-page-p *pages*))
    (dolist (group *reading-paths*)
      (format out "<div><h3>~A</h3>" (h (first group)))
      (dolist (entry (rest group)) (write-string (apply #'page-link entry) out))
      (write-string "</div>" out))
    (write-string "</div></nav>" out)))

(defun catalog-content ()
  (with-output-to-string (out)
    (format out "<h1>All documents</h1><p class=\"catalog-intro\">Browse ~:D pages by collection or <a data-search-open href=\"~A\">search the manual</a>.</p>"
            (count-if #'content-page-p *pages*) (h (relative-url "search.html")))
    (dolist (group *groups*)
      (destructuring-bind (key title description) group
        (let ((members (loop for p in *pages* when (and (content-page-p p) (equal (page-group p) key)) collect p)))
          (format out "<details class=\"collection\" id=\"~A\"><summary><span>~A</span> <span>~:D page~:P</span></summary><p>~A</p><ul>"
                  key (h title) (length members) (h description))
          (dolist (page members)
            (let ((path (or (page-source page) (page-route page))))
              (format out "<li><a href=\"~A\">~A</a><span>~A</span></li>"
                      (h (relative-url (page-route page))) (h (page-title page)) (h path))))
          (write-string "</ul><a href=\"#main\">Back to collections ↑</a></details>" out))))))

(defun search-content ()
  (format nil "<h1>Search the manual</h1>~A<noscript><p>Search requires JavaScript. Browse <a href=\"~A\">all documents</a> without it.</p></noscript>"
          (search-form "page") (h (relative-url "library.html"))))

(defun synthetic-page (route title description)
  (make-page :route route :title title :description description :group "start"))

(defun prepare-pages ()
  (let ((sources (source-files)))
    (setf *pages* (loop for source in sources collect
                   (make-page :source source :route (route-for source) :group (group-for source)))))
  (setf *source-hashes* (source-hashes))
  (mapc #'render-markdown *pages*)
  (setf *pages* (append *pages* (prepare-code-pages)))
  (check-editorial-code)
  (let* ((home (synthetic-page "index.html" "ArcDocDB — Documentation"
                               "The complete ArcDocDB manual: an append-only Common Lisp document database. Implementation, architecture, specifications, decisions and evidence."))
         (catalog (synthetic-page "library.html" "All documents" "The complete ArcDocDB documentation, including architecture, specification, ADRs, implementation contracts and verification."))
         (search (synthetic-page "search.html" "Search" "Search the complete ArcDocDB documentation locally in your browser.")))
    (setf *pages* (append (list home catalog search) *pages*))
    (let ((*current-page* home)) (setf (page-html home) (home-content)))
    (let ((*current-page* catalog)) (setf (page-html catalog) (catalog-content)))
    (let ((*current-page* search)) (setf (page-html search) (search-content))))
  (loop for page in *pages* for n from 0 do
    (setf (page-reference page) (format nil "page-~4,'0D" n))))

(defun write-codex-manifest (stage)
  (let ((manual (with-output-to-string (out)
                  (dolist (page *pages*)
                    ;; The numeric section title is internal; the custom template
                    ;; emits the original Markdown title and stable public route.
                    (format out "@begin[ref=~A](section)~%@title(~A)~%@arc:page[path=\"~A\"]()~%@end(section)~%~%"
                            (page-reference page) (page-reference page)
                            (or (page-source page) (page-route page)))))))
    (write-text (merge-pathnames "manual.scr" stage) manual)
    (with-open-file (out (merge-pathnames "manifest.lisp" stage) :direction :output :if-exists :supersede)
      (let ((*print-pretty* t))
        (write '(:docstring-markup-format :scriba :systems nil
                 :documents ((:title "ArcDocDB documentation" :authors ("Giacomo Picchiarelli")
                              :output-format (:type :multi-html :template :arc)
                              :sources ("manual.scr")))) :stream out)))))

(defun publish-output (stage output)
  (dolist (page *pages*)
    (write-text (merge-pathnames (page-route page) output)
                (read-text (merge-pathnames
                            (format nil "build/arcdocdb-documentation/html/~A.html" (page-reference page)) stage))))
  (let ((search (append (loop for page in *pages* when (or (page-source page) (eq (page-kind page) :code)) collect
                 (object "title" (page-title page) "url" (page-route page) "group" (group-title (page-group page))
                         "kind" (if (eq (page-kind page) :code) "code" "markdown")
                         "path" (or (page-source page) (page-route page)) "text" (page-text page)))
                       (loop for entry in *code-entries* collect
                         (object "title" (code-display entry) "url" (code-entry-url entry) "group" "Code reference"
                                 "kind" "symbol" "path" (code-entry-file entry)
                                 "text" (format nil "~A ~A ~A ~A" (code-kind-label entry)
                                                (let ((signature (or (code-entry-signature entry) "")))
                                                  (subseq signature 0 (min 4096 (length signature))))
                                                (or (code-entry-declaration entry) "")
                                                (or (code-entry-doc entry) "")))))))
    (write-text (merge-pathnames "search-index.json" output) (json search)))
  (let ((hashes (source-hashes)))
    (maphash (lambda (source digest)
               (unless (equal digest (gethash source hashes))
                 (error "Documentation source changed during rendering: ~A" source))) *source-hashes*)
    (write-text (merge-pathnames "manifest.json" output)
              (json (object "generator" "CommonDoc Codex" "revision" *revision*
                            "workingTree" (if *local-build* "local-preview" "clean")
                              "code" (code-manifest)
                              "pages" (loop for page in *pages* when (page-source page) collect
                                        (object "source" (page-source page) "url" (page-route page)
                                                "sha256" (gethash (page-source page) hashes)))))))
  (write-text (merge-pathnames ".nojekyll" output) "")
  (write-text (merge-pathnames "robots.txt" output) (format nil "User-agent: *~%Allow: /~%Sitemap: ~Asitemap.xml~%" *site-url*))
  (write-text (merge-pathnames "sitemap.xml" output)
              (with-output-to-string (out)
                (write-string "<?xml version=\"1.0\" encoding=\"UTF-8\"?><urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">" out)
                (dolist (page *pages*)
                  (format out "<url><loc>~A~A</loc></url>" (h *site-url*) (h (page-route page))))
                (write-string "</urlset>" out)))
  (let ((missing (synthetic-page "404.html" "Page not found" "Find your way back to the ArcDocDB documentation.")))
    (write-text (merge-pathnames "404.html" output)
                (cl-ppcre:regex-replace
                 "<head>"
                 (shell missing (format nil "<div class=\"not-found\"><p class=\"eyebrow\">404</p><h1>Page not found</h1><p>The document may have moved. Browse the index or search by title.</p><a href=\"~Alibrary.html\">All documents →</a></div>" (h *site-url*)))
                 (format nil "<head><base href=\"~A\">" (h *site-url*)))))
  (copy-assets-tree (merge-pathnames "assets/" *root*) (merge-pathnames "assets/" output))
  (copy-publication-files output)
  (dolist (name '("site.css" "site.js"))
    (let ((target (merge-pathnames (concatenate 'string "static/" name) output)))
      (ensure-directories-exist target)
      (uiop:copy-file (merge-pathnames (concatenate 'string "tools/pages/" name) *root*) target)))
  (dolist (name '("mermaid.min.js"))
    (uiop:copy-file (merge-pathnames (concatenate 'string "_build/docs/vendor/" name) *root*)
                    (merge-pathnames (concatenate 'string "static/" name) output))))

(defun build (root arguments)
  (let* ((*root* root)
         (*repository* (or (uiop:getenv "GITHUB_REPOSITORY") "gipidevdor/ArcDocDB"))
         (*local-build* (plusp (length (git "status" "--porcelain"))))
         (*revision* (git "rev-parse" "HEAD"))
         (*source-ref* (if *local-build* "main" *revision*))
         (*site-url* (or (uiop:getenv "DOCS_SITE_URL") "https://gipidevdor.github.io/ArcDocDB/"))
         (*pages* nil)
         (*source-hashes* nil)
         (*notice-data* nil)
         (stage (merge-pathnames "_build/docs/codex/" root))
         (output (merge-pathnames "_build/site/" root)))
    (unless (or (null arguments) (equal arguments '("--test"))) (error "Usage: build.lisp [--test]"))
    (unless (and (cl-ppcre:scan "^https://[A-Za-z0-9.-]+(?::[0-9]+)?/[A-Za-z0-9_./-]*/?$" *site-url*)
                 (char= (char *site-url* (1- (length *site-url*))) #\/))
      (error "DOCS_SITE_URL must be an HTTPS site URL ending in /."))
    (unless (cl-ppcre:scan "^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$" *repository*)
      (error "Invalid GITHUB_REPOSITORY."))
    (prepare-publication)
    (check-editorial-sources)
    (prepare-pages)
    (when arguments
      (load (merge-pathnames "tools/pages/tests.lisp" root))
      (run-tests)
      (load (merge-pathnames "tools/pages/code-tests.lisp" root))
      (run-code-tests))
    ;; Codex resolves a system's manifest through ASDF. This documentation-only
    ;; system has no product dependency and is registered only in this process.
    (write-text (merge-pathnames "arcdocdb-manual.asd" stage)
                (format nil "(asdf:defsystem \"arcdocdb-manual\" :pathname ~S)~%" root))
    (asdf:load-asd (merge-pathnames "arcdocdb-manual.asd" stage))
    (write-codex-manifest stage)
    (codex:document :arcdocdb-manual :manifest-path (merge-pathnames "manifest.lisp" stage))
    ;; Delete only this builder's fixed output, after Codex completed successfully.
    (when (probe-file output) (uiop:delete-directory-tree output :validate t))
    (ensure-directories-exist output)
    (publish-output stage output)
    (format t "~&CommonDoc Codex: ~D Markdown documents; site written to ~A~%" (count-if #'page-source *pages*) output)
    (when arguments
      (verify-site output)
      (verify-publication-gates output))))
