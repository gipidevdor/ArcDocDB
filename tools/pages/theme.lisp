(in-package #:arcdocdb.pages)

(defun navigation ()
  (with-output-to-string (out)
    (dolist (group *navigation*)
      (format out "<div class=\"nav-group\"><p>~A</p><ul>" (h (first group)))
      (dolist (entry (rest group))
        (destructuring-bind (source label) entry
          (format out "<li><a href=\"~A\"~A>~A</a></li>"
                  (h (page-url source))
                  (if (equal source (or (page-source *current-page*) (page-route *current-page*))) " aria-current=\"page\"" "")
                  (h label))))
      (write-string "</ul></div>" out))
    (format out "<a class=\"library-link\" href=\"~A\">All documents <span aria-hidden=\"true\">→</span></a>"
            (h (relative-url "library.html")))))

(defun header ()
  (with-output-to-string (out)
    (format out "<a class=\"skip-link\" href=\"#main\">Skip to content</a>
<header class=\"site-header\"><a class=\"wordmark\" href=\"~A\">
<picture><source media=\"(prefers-color-scheme: dark)\" srcset=\"~A\"><img src=\"~A\" width=\"26\" height=\"26\" alt=\"\"></picture>ArcDocDB</a>
<nav class=\"primary\" aria-label=\"Main\">~A~A<a href=\"https://github.com/~A\">GitHub <span aria-hidden=\"true\">↗</span></a></nav>
<div class=\"header-actions\">
<a class=\"search-trigger\" data-search-open href=\"~A\" aria-label=\"Search the manual\" aria-keyshortcuts=\"Control+k Meta+k\">
<svg width=\"17\" height=\"17\" viewBox=\"0 0 20 20\" aria-hidden=\"true\"><circle cx=\"8.5\" cy=\"8.5\" r=\"6\"/><path d=\"m13 13 4.5 4.5\"/></svg>
<span>Search</span><kbd aria-hidden=\"true\">Ctrl / ⌘ K</kbd></a>
<button class=\"theme-toggle\" type=\"button\" hidden aria-label=\"Appearance: system\"><svg width=\"18\" height=\"18\" viewBox=\"0 0 20 20\" aria-hidden=\"true\">
<g class=\"system\"><circle cx=\"10\" cy=\"10\" r=\"8\"/><path d=\"M10 2a8 8 0 0 1 0 16Z\" fill=\"currentColor\"/></g>
<g class=\"light\"><circle cx=\"10\" cy=\"10\" r=\"4\"/><path d=\"M10 1v2m0 14v2M1 10h2m14 0h2M3.6 3.6 5 5m10 10 1.4 1.4m0-12.8L15 5M5 15l-1.4 1.4\"/></g>
<path class=\"dark\" d=\"M17.6 12.5A8 8 0 0 1 7.5 2.4a8 8 0 0 0 10.1 10.1Z\"/></svg></button>
<details class=\"mobile-navigation\"><summary aria-label=\"Menu\"><svg width=\"19\" height=\"19\" viewBox=\"0 0 20 20\" aria-hidden=\"true\"><path d=\"M2 6h16M2 14h16\"/></svg></summary>
<nav aria-label=\"Mobile documentation\">~A<a href=\"https://github.com/~A\">GitHub <span aria-hidden=\"true\">↗</span></a></nav></details></div></header>"
            (h (relative-url "index.html"))
            (h (relative-url "assets/img/mark-dark.svg"))
            (h (relative-url "assets/img/mark-light.svg"))
            (page-link "library.html" "All documents")
            (page-link "api/index.html" "Code reference")
            (h *repository*) (h (relative-url "search.html")) (navigation) (h *repository*))))

(defun footer ()
  (with-output-to-string (out)
    (format out "<footer class=\"site-footer\"><div><span>© 2026 Giacomo Picchiarelli · <a href=\"~A\">BSD 2-Clause</a></span><span>Built with <a href=\"https://github.com/CommonDoc/codex\">CommonDoc Codex</a> · ~A</span></div><nav aria-label=\"Publication\">"
            (h (relative-url "licenses/ArcDocDB-BSD-2-Clause.txt"))
            (if *local-build* "Local preview · uncommitted changes"
                (format nil "Edition ~A" (h (subseq *revision* 0 7)))))
    (dolist (entry '(("docs/legal/README.md" "Publication")
                     ("docs/legal/privacy.md" "Privacy")
                     ("docs/legal/third-party.md" "Licenses & notices")
                     ("docs/legal/accessibility.md" "Accessibility")))
      (write-string (apply #'page-link entry) out))
    (write-string "<a href=\"https://github.com/gipidevdor\">GitHub contact</a>" out)
    (write-string "</nav></footer>" out)))

(defun contents-list (page)
  (with-output-to-string (out)
    (write-string "<ol>" out)
    (loop for (id text level) in (page-headings page) do
      (format out "<li~A><a href=\"#~A\">~A</a></li>"
              (if (equal level "h3") " class=\"toc-subsection\"" "") (h id) (h text)))
    (write-string "</ol>" out)))

(defun article-heading (page contents)
  (let* ((group (page-group page))
         (title (group-title group))
         (kind (page-classification page)))
    (with-output-to-string (out)
      (format out "<div class=\"article-heading\"><nav aria-label=\"Breadcrumb\"><a href=\"~A#~A\">~A</a>"
              (h (relative-url "library.html")) (h group) (h title))
      (when (and (not (equal kind title)) (not (member group '("design" "decisions") :test #'equal)))
        (format out " <span aria-hidden=\"true\">/</span> ~A" (h kind)))
      (when (member group '("design" "decisions") :test #'equal)
        (format out " <span aria-hidden=\"true\">/</span> ~A"
                (page-link "docs/implementazione/README.md" "Current capabilities")))
      (write-string "</nav>" out)
      (when contents
        (format out "<details class=\"mobile-toc\"><summary>On this page</summary>~A</details>" contents))
      (write-string "</div>" out))))

(defun article-footer (page)
  (let* ((siblings (remove-if-not (lambda (p) (equal (page-group p) (page-group page)))
                                  (remove-if-not #'page-source *pages*)))
         (position (position page siblings))
         (previous (and position (> position 0) (nth (1- position) siblings)))
         (next (and position (nth (1+ position) siblings))))
    (with-output-to-string (out)
      (format out "<div class=\"source-note\"><a href=\"~A\">View Markdown source ↗</a><span>~A</span></div>"
              (h (source-url (page-source page))) (h (page-source page)))
      (write-string "<nav class=\"page-neighbors\" aria-label=\"Related reading\">" out)
      (dolist (entry (list (list previous "Previous") (list next "Next")))
        (destructuring-bind (item label) entry
          (when item
            (format out "<a href=\"~A\"><span>~A</span>~A <span aria-hidden=\"true\">~A</span></a>"
                    (h (relative-url (page-route item))) label (h (page-title item))
                    (if (equal label "Next") "→" "←")))))
      (write-string "</nav>" out))))

(defun search-form (context)
  (let ((page (equal context "page")))
    (format nil "<form class=\"search-form~A\" role=\"search\"><label for=\"~A-query\">Words, identifiers or design decisions</label>
<div><input id=\"~A-query\" type=\"search\" maxlength=\"160\" placeholder=\"Try recovery, CRC32C or ADR 0073\" autocomplete=\"off\" disabled>~A</div></form>
<p class=\"search-status\" role=\"status\">Search runs locally in your browser.</p><ol class=\"search-results\"></ol>"
            (if page " page-search" "") context context
            (if page "<button type=\"submit\" disabled>Search</button>" ""))))

(defun search-ui ()
  (format nil "<dialog class=\"search-dialog\" aria-labelledby=\"search-title\">
<div class=\"search-dialog-heading\"><h2 id=\"search-title\">Search the manual</h2><button type=\"button\" data-search-close aria-label=\"Close search\">Esc</button></div>
~A</dialog>" (search-form "dialog")))

(defun shell (page content)
  (let* ((*current-page* page)
         (home (equal (page-route page) "index.html"))
         (article (or (page-source page) (eq (page-kind page) :code)))
         (contents (and article (page-headings page) (contents-list page)))
         (canonical (concatenate 'string *site-url* (page-route page))))
    (with-output-to-string (out)
      (format out "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">
<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; base-uri 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self'; connect-src 'self'; form-action 'none'; object-src 'none'\"><meta name=\"referrer\" content=\"no-referrer\">
<title>~A~A</title><meta name=\"description\" content=\"~A\"><meta name=\"generator\" content=\"CommonDoc Codex · ArcDocDB\"><meta name=\"color-scheme\" content=\"light dark\">
<link rel=\"canonical\" href=\"~A\"><meta property=\"og:title\" content=\"~A\"><meta property=\"og:description\" content=\"~A\"><meta property=\"og:type\" content=\"website\"><meta property=\"og:url\" content=\"~A\">
<link rel=\"icon\" href=\"~A\" type=\"image/svg+xml\"><link rel=\"stylesheet\" href=\"~A\"><script defer src=\"~A\"></script>"
              (h (page-title page)) (if (or home (uiop:string-prefix-p "ArcDocDB" (page-title page))) "" " — ArcDocDB")
              (h (page-description page)) (h canonical) (h (page-title page))
              (h (page-description page)) (h canonical)
              (h (relative-url "assets/img/mark-light.svg"))
              (h (relative-url "static/site.css")) (h (relative-url "static/site.js")))
      (when (search "class=\"mermaid\"" content)
        (format out "<script defer src=\"~A\"></script>" (h (relative-url "static/mermaid.min.js"))))
      (format out "</head><body class=\"~A\" data-root=\"~A\">~A"
              (cond (home "home") (article "document") (t "catalog")) (h (relative-url "")) (header))
      (unless home
        (format out "<aside class=\"sidebar\"><nav aria-label=\"Documentation\">~A</nav></aside>" (navigation)))
      (write-string "<main id=\"main\" tabindex=\"-1\">" out)
      (when article (write-string (article-heading page contents) out))
      (format out "<article class=\"~A\">~A</article>" (if article "prose" "editorial") content)
      (when (page-source page) (write-string (article-footer page) out))
      (write-string "</main>" out)
      (when contents
        (format out "<aside class=\"page-toc\"><nav aria-label=\"On this page\"><p>On this page</p>~A</nav><a class=\"back-top\" href=\"#main\">Back to top ↑</a></aside>" contents))
      (write-string (footer) out)
      (write-string (search-ui) out)
      (write-string "</body></html>" out))))

(defclass arc-template (common-html.template:template)
  ((output-directory :initarg :output-directory) (options :initarg :options)))

(defmethod initialize-instance :after ((template arc-template) &key)
  (ensure-directories-exist (slot-value template 'output-directory)))

(defmethod common-html.template:render-section
    ((template arc-template) (document common-doc:document) (section common-doc:section) content)
  (declare (ignore template document))
  (let ((page (or (find (common-doc:reference section) *pages* :key #'page-reference :test #'equal)
                  (error "CommonDoc Codex emitted an unknown section."))))
    (shell page content)))

(setf (gethash :arc codex.tmpl:*template-database*) (find-class 'arc-template))
