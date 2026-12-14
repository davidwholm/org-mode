;;; ox-typst.el --- Typst back-end for Org export engine -*- lexical-binding: t; -*-

;; Author: David Holmqvist
;; Keywords: outlines, typst, wp

;; This file belongs to our fork of Org (branch typst) and is not
;; part of GNU Emacs.

;;; Commentary:
;;
;; An Org export back-end for Typst.  It knows the Typst syntax of
;; this Org fork, which it passes through as it is:
;;
;; - "$...$" math (`typst-fragment', with "#+STARTUP: typst");
;; - lines with a Typst call, like "#figure(...)" (`typst-call');
;; - "#+begin_typst" blocks (`typst-block');
;; - "#+typst:" lines (`keyword').  Those before the first heading
;;   form the preamble, ahead of the title; the others stay in place.
;;
;; Special blocks become calls of the Typst function of the same name
;; (see `org-typst-special-blocks'), so that
;;
;;   #+begin_definition :name [Group]
;;   A set $G$ with ...
;;   #+end_definition
;;
;; becomes "#definition(name: [Group])[A set $G$ with ...]".  Text
;; before the first ":key" in the parameters is a positional argument,
;; and a key without value means true.
;;
;; The rest of Org maps to Typst markup: headings with labels, emphasis,
;; lists, tables, links and cross-references, footnotes, images, source
;; and example blocks, quotes and figures for captioned or named
;; elements.  "#+attr_typst:" passes extra arguments to images and
;; tables, such as ":width 50%".  LaTeX math has no Typst equivalent,
;; see `org-typst-latex-function'.
;;
;; Export with C-c C-e y, or `org-typst-export-to-pdf', which runs
;; `org-typst-compiler'.

;;; Code:

(require 'cl-lib)
(require 'ox)
(require 'org-element)

(defvar org-element-typst-math)
(declare-function org-attach-link-expand "org-attach")


;;;; User options

(defgroup org-export-typst nil
  "Options for exporting Org mode files to Typst."
  :tag "Org Export Typst"
  :group 'org-export)

(defcustom org-typst-compiler "typst"
  "The Typst executable used by `org-typst-export-to-pdf'."
  :type 'string)

(defcustom org-typst-compiler-args nil
  "Extra arguments for \"typst compile\", such as \"--root\" and a directory."
  :type '(repeat string))

(defcustom org-typst-preamble ""
  "Typst source put at the start of every exported document.
It comes before the \"#+typst:\" lines of the document's preamble."
  :type 'string)

(defcustom org-typst-heading-numbering "1.1"
  "Typst numbering pattern of headings, when sections are numbered."
  :type 'string)

(defcustom org-typst-special-blocks t
  "Special blocks exported as calls of Typst functions.
t means every special block: \"#+begin_NAME\" calls the function NAME.
Otherwise this is a list whose elements are a block name, or a cons
\(NAME . FUNCTION) to call the Typst function FUNCTION for blocks
NAME.  Names are compared without regard to case.  Other special
blocks export their contents only."
  :type '(choice (const :tag "All special blocks" t)
                 (repeat (choice (string :tag "Block name")
                                 (cons (string :tag "Block name")
                                       (string :tag "Typst function"))))))

(defcustom org-typst-latex-function nil
  "Function translating LaTeX math to Typst, or nil.
It is called with the LaTeX source of a fragment or environment, and
returns Typst markup.  nil means LaTeX is exported as raw text."
  :type '(choice (const :tag "Raw text" nil) function))


;;;; Back-end

(org-export-define-backend 'typst
  '((bold . org-typst-bold)
    (center-block . org-typst-center-block)
    (clock . ignore)
    (code . org-typst-code)
    (drawer . org-typst-drawer)
    (dynamic-block . org-typst-dynamic-block)
    (entity . org-typst-entity)
    (example-block . org-typst-example-block)
    (export-block . org-typst-export-block)
    (export-snippet . org-typst-export-snippet)
    (fixed-width . org-typst-fixed-width)
    (footnote-definition . ignore)
    (footnote-reference . org-typst-footnote-reference)
    (headline . org-typst-headline)
    (horizontal-rule . org-typst-horizontal-rule)
    (inline-src-block . org-typst-inline-src-block)
    (inlinetask . org-typst-inlinetask)
    (italic . org-typst-italic)
    (item . org-typst-item)
    (keyword . org-typst-keyword)
    (latex-environment . org-typst-latex-environment)
    (latex-fragment . org-typst-latex-fragment)
    (line-break . org-typst-line-break)
    (link . org-typst-link)
    (node-property . ignore)
    (paragraph . org-typst-paragraph)
    (plain-list . org-typst-plain-list)
    (plain-text . org-typst-plain-text)
    (planning . ignore)
    (property-drawer . ignore)
    (quote-block . org-typst-quote-block)
    (radio-target . org-typst-radio-target)
    (section . org-typst-section)
    (special-block . org-typst-special-block)
    (src-block . org-typst-src-block)
    (statistics-cookie . org-typst-statistics-cookie)
    (strike-through . org-typst-strike-through)
    (subscript . org-typst-subscript)
    (superscript . org-typst-superscript)
    (table . org-typst-table)
    (table-cell . org-typst-table-cell)
    (table-row . org-typst-table-row)
    (target . org-typst-target)
    (template . org-typst-template)
    (timestamp . org-typst-timestamp)
    (typst-block . org-typst-typst-block)
    (typst-call . org-typst-typst-call)
    (typst-fragment . org-typst-typst-fragment)
    (underline . org-typst-underline)
    (verbatim . org-typst-verbatim)
    (verse-block . org-typst-verse-block))
  :menu-entry
  '(?y "Export to Typst"
       ((?T "As Typst buffer" org-typst-export-as-typst)
        (?t "As Typst file" org-typst-export-to-typst)
        (?p "As PDF file" org-typst-export-to-pdf)
        (?o "As PDF file and open"
            (lambda (a s v b)
              (if a (org-typst-export-to-pdf t s v b)
                (org-open-file (org-typst-export-to-pdf nil s v b)))))))
  :options-alist
  '((:typst-math nil nil org-element-typst-math)
    (:typst-preamble nil nil org-typst-preamble)
    (:typst-heading-numbering nil nil org-typst-heading-numbering)
    (:typst-special-blocks nil nil org-typst-special-blocks)
    (:typst-latex-function nil nil org-typst-latex-function)))


;;;; Helpers

(defun org-typst--escape (text)
  "Escape the characters of TEXT that are special in Typst markup.
Structure at the start of a line is escaped by `org-typst-paragraph'."
  (let ((text (replace-regexp-in-string
               "[]\\\\#$*_`<>@[~]" "\\\\\\&" text)))
    ;; Two slashes start a comment.
    (replace-regexp-in-string
     "//+" (lambda (m) (mapconcat (lambda (_) "\\/") m "")) text t t)))

(defun org-typst--string (text)
  "Return TEXT as a Typst string literal."
  (concat "\""
          (replace-regexp-in-string
           "[\\\"\n\t]"
           (lambda (m) (pcase m ("\n" "\\n") ("\t" "\\t") (_ (concat "\\" m))))
           text t t)
          "\""))

(defun org-typst--label-name (datum info)
  "Return the name of the Typst label of DATUM.
A headline's CUSTOM_ID, or an element's name, is used when it is a
valid label name."
  (let ((name (if (org-element-type-p datum 'headline)
                  (org-element-property :CUSTOM_ID datum)
                (org-element-property :name datum))))
    (if (and name (string-match-p "\\`[[:alnum:]_.:-]+\\'" name))
        name
      (org-export-get-reference datum info))))

(defun org-typst--label (datum info)
  "Return the Typst label of DATUM, like \"<org1234>\"."
  (format "<%s>" (org-typst--label-name datum info)))

(defun org-typst--indent (text width)
  "Indent the lines of TEXT after the first by WIDTH spaces.
Blank lines stay empty."
  (replace-regexp-in-string "\n\\([^\n]\\)"
                            (concat "\n" (make-string width ?\s) "\\1")
                            text t))

(defun org-typst--attributes (element)
  "Return the \"#+attr_typst:\" arguments of ELEMENT, as Typst arguments.
Each \":key value\" becomes \"key: value\"."
  (let ((attrs (org-export-read-attribute :attr_typst element)))
    (mapconcat (lambda (pair)
                 (format "%s: %s" (substring (symbol-name (car pair)) 1)
                         (cadr pair)))
               (seq-partition attrs 2)
               ", ")))

(defun org-typst--with-args (expression args)
  "Add ARGS, a string of Typst arguments, to the call EXPRESSION."
  (if (string-empty-p args)
      expression
    (replace-regexp-in-string ")\\'" (concat ", " args ")") expression t t)))

(defun org-typst--captioned-p (element)
  "Return non-nil if ELEMENT has a caption or a name."
  (or (org-element-property :caption element)
      (org-element-property :name element)))

(defun org-typst--figure (expression element info)
  "Return the Typst EXPRESSION of ELEMENT, as a figure if it has a caption.
EXPRESSION is in code mode.  An element with a name gets a label too."
  (if (not (org-typst--captioned-p element))
      ;; Raw blocks are markup already.
      (concat (if (string-prefix-p "`" expression) "" "#") expression "\n")
    (let ((caption (org-export-get-caption element)))
      (concat "#figure(\n  " (org-typst--indent expression 2)
              (if caption
                  (format ",\n  caption: [%s],\n)"
                          (org-trim (org-export-data caption info)))
                ",\n)")
              (if (org-element-property :name element)
                  (org-typst--label element info)
                "")
              "\n"))))

(defun org-typst--raw-block (code lang)
  "Return a Typst raw block of CODE in language LANG, or nil."
  (let* ((runs (let ((start 0) (longest 0))
                 (while (string-match "`+" code start)
                   (setq longest (max longest (- (match-end 0) (match-beginning 0)))
                         start (match-end 0)))
                 longest))
         (fence (make-string (max 3 (1+ runs)) ?`)))
    (concat fence (or lang "") "\n"
            code (if (string-suffix-p "\n" code) "" "\n")
            fence)))


;;;; Document

(defun org-typst--preamble-keyword-p (keyword &optional info)
  "Return non-nil if KEYWORD is a \"#+typst:\" line before the first heading.
With INFO, the communication channel, return nil for exports of the
body only, which have no preamble."
  (and (equal (org-element-property :key keyword) "TYPST")
       (not (memq 'body-only (plist-get info :export-options)))
       (let ((section (org-element-parent keyword)))
         (and (org-element-type-p section 'section)
              (org-element-type-p (org-element-parent section) 'org-data)))))

(defun org-typst--plain (data)
  "Return the Org DATA, such as a title, as plain text."
  (org-trim (substring-no-properties (org-element-interpret-data data))))

(defun org-typst-template (contents info)
  "Return the complete Typst document around CONTENTS.
INFO is the communication channel."
  (let* ((title (plist-get info :title))
         (author (and (plist-get info :with-author) (plist-get info :author)))
         (date (and (plist-get info :with-date) (org-export-get-date info)))
         (language (plist-get info :language))
         (toc (plist-get info :with-toc))
         (preamble (org-element-map (plist-get info :parse-tree) 'keyword
                     (lambda (k)
                       (and (org-typst--preamble-keyword-p k)
                            (org-element-property :value k)))
                     info)))
    (concat
     (when (or title author)
       (concat "#set document("
               (string-join
                (delq nil
                      (list (and title (format "title: [%s]"
                                               (org-export-data title info)))
                            (and author (format "author: %s"
                                                (org-typst--string
                                                 (org-typst--plain author))))))
                ", ")
               ")\n"))
     (when (org-string-nw-p language)
       (format "#set text(lang: %s)\n" (org-typst--string language)))
     (when (plist-get info :section-numbers)
       (format "#set heading(numbering: %s)\n"
               (org-typst--string (plist-get info :typst-heading-numbering))))
     (when (org-string-nw-p (plist-get info :typst-preamble))
       (concat (org-trim (plist-get info :typst-preamble)) "\n"))
     (mapconcat (lambda (s) (concat s "\n")) preamble "")
     "\n"
     (when (and title (plist-get info :with-title))
       "#title()\n")
     (when (or author date)
       (concat "#align(center)["
               (string-join
                (delq nil (list (and author (org-export-data author info))
                                (and date (org-export-data date info))))
                " \\\n")
               "]\n"))
     (when toc
       (if (wholenump toc)
           (format "#outline(depth: %d)\n" toc)
         "#outline()\n"))
     "\n"
     contents)))

(defun org-typst-section (_section contents _info)
  "Transcode a section: its CONTENTS."
  contents)

(defun org-typst-headline (headline contents info)
  "Transcode HEADLINE, with its CONTENTS, into Typst.
INFO is the communication channel."
  (unless (org-element-property :footnote-section-p headline)
    (let* ((todo (and (plist-get info :with-todo-keywords)
                      (org-element-property :todo-keyword headline)))
           (priority (and (plist-get info :with-priority)
                          (org-element-property :priority headline)))
           (tags (and (plist-get info :with-tags)
                      (org-export-get-tags headline info)))
           (title (concat
                   (and todo (concat (org-typst--escape todo) " "))
                   (and priority (format "\\[\\#%c\\] " priority))
                   (org-export-data (org-element-property :title headline) info)
                   (and tags
                        (format " #h(1fr) #smallcaps[%s]"
                                (org-typst--escape (string-join tags ":"))))))
           (label (org-typst--label headline info)))
      (if (org-export-low-level-p headline info)
          ;; Deeper than the H: option: a paragraph.
          (concat "#strong[" title "]" label "\n\n" contents)
        (let ((level (org-export-get-relative-level headline info)))
          (concat
           (if (or (org-export-numbered-headline-p headline info)
                   (not (plist-get info :section-numbers)))
               (concat (make-string level ?=) " " title " " label)
             (format "#heading(level: %d, numbering: none)[%s] %s"
                     level title label))
           "\n\n" contents))))))

(defun org-typst-inlinetask (inlinetask contents info)
  "Transcode INLINETASK, with its CONTENTS: a block with its title.
INFO is the communication channel."
  (format "#block[#strong[%s] \\\n%s]\n"
          (org-export-data (org-element-property :title inlinetask) info)
          (or contents "")))


;;;; Markup

(defconst org-typst--label-or-reference-re
  "\\(?:<[[:alnum:]_.:-]+>\\|\\(?:^\\|[^[:alnum:]_]\\)\\(@[[:alpha:]_][[:alnum:]_.:-]*[[:alnum:]_]\\)\\)"
  "Regexp matching a Typst label, or a reference in group 1.")

(defun org-typst-plain-text (text info)
  "Transcode plain TEXT, escaping it.
With Typst math, Typst labels like \"<eq>\" and references like
\"@eq\" stay as they are.  INFO is the communication channel."
  (if (not (plist-get info :typst-math))
      (org-typst--escape text)
    (let ((start 0) parts)
      (while (string-match org-typst--label-or-reference-re text start)
        (let ((b (or (match-beginning 1) (match-beginning 0)))
              (e (match-end 0)))
          (push (org-typst--escape (substring text start b)) parts)
          (push (substring text b e) parts)
          (setq start e)))
      (push (org-typst--escape (substring text start)) parts)
      (apply #'concat (nreverse parts)))))

(defun org-typst-bold (_bold contents _info)
  "Transcode bold CONTENTS."
  (format "#strong[%s]" contents))

(defun org-typst-italic (_italic contents _info)
  "Transcode italic CONTENTS."
  (format "#emph[%s]" contents))

(defun org-typst-underline (_underline contents _info)
  "Transcode underlined CONTENTS."
  (format "#underline[%s]" contents))

(defun org-typst-strike-through (_strike-through contents _info)
  "Transcode struck-through CONTENTS."
  (format "#strike[%s]" contents))

(defun org-typst-subscript (_subscript contents _info)
  "Transcode subscript CONTENTS."
  (format "#sub[%s]" contents))

(defun org-typst-superscript (_superscript contents _info)
  "Transcode superscript CONTENTS."
  (format "#super[%s]" contents))

(defun org-typst--inline-raw (value &optional lang)
  "Return inline raw text VALUE, in language LANG if non-nil."
  (if (and (not lang) (not (string-search "`" value))
           (not (string-search "\n" value)))
      (concat "`" value "`")
    (format "#raw(%s%s)" (org-typst--string value)
            (if lang (format ", lang: %s" (org-typst--string lang)) ""))))

(defun org-typst-code (code _contents _info)
  "Transcode CODE as inline raw text."
  (org-typst--inline-raw (org-element-property :value code)))

(defun org-typst-verbatim (verbatim _contents _info)
  "Transcode VERBATIM as inline raw text."
  (org-typst--inline-raw (org-element-property :value verbatim)))

(defun org-typst-inline-src-block (inline-src-block _contents _info)
  "Transcode INLINE-SRC-BLOCK as inline raw text."
  (org-typst--inline-raw (org-element-property :value inline-src-block)
                         (org-element-property :language inline-src-block)))

(defun org-typst-entity (entity _contents _info)
  "Transcode ENTITY as its Unicode character."
  (org-typst--escape (org-element-property :utf-8 entity)))

(defun org-typst-line-break (_line-break _contents _info)
  "Transcode a line break."
  "\\\n")

(defun org-typst-statistics-cookie (cookie _contents _info)
  "Transcode a statistics COOKIE as text."
  (org-typst--escape (org-element-property :value cookie)))

(defun org-typst-timestamp (timestamp _contents info)
  "Transcode TIMESTAMP as text.
INFO is the communication channel."
  (org-typst--escape
   (org-timestamp-translate timestamp (plist-get info :with-timestamps))))

(defun org-typst-paragraph (paragraph contents info)
  "Transcode PARAGRAPH, with its CONTENTS.
Text at the start of a line that Typst would read as a list item,
a heading or a term is escaped.  INFO is the communication
channel."
  (if-let* ((image (org-typst--standalone-image paragraph info)))
      image
    (replace-regexp-in-string
     "^\\([ \t]*\\)\\([-+=/]\\|[0-9]+\\.\\)\\([ \t]\\|$\\)"
     "\\1\\\\\\2\\3" contents)))


;;;; Blocks

(defun org-typst-center-block (_center-block contents _info)
  "Transcode a center block, with its CONTENTS."
  (format "#align(center)[\n%s]\n" (or contents "")))

(defun org-typst-quote-block (_quote-block contents _info)
  "Transcode a quote block, with its CONTENTS."
  (format "#quote(block: true)[\n%s]\n" (or contents "")))

(defun org-typst-verse-block (_verse-block contents _info)
  "Transcode a verse block: its CONTENTS, with line breaks kept."
  (format "#block[\n%s]\n"
          (replace-regexp-in-string "\\([^\n]\\)\n\\([^\n]\\)" "\\1 \\\\\n\\2"
                                    (or contents ""))))

(defun org-typst-drawer (_drawer contents _info)
  "Transcode a drawer: its CONTENTS."
  contents)

(defun org-typst-dynamic-block (_dynamic-block contents _info)
  "Transcode a dynamic block: its CONTENTS."
  contents)

(defun org-typst-horizontal-rule (_horizontal-rule _contents _info)
  "Transcode a horizontal rule."
  "#line(length: 100%)\n")

(defun org-typst-src-block (src-block _contents info)
  "Transcode SRC-BLOCK as a raw block.
INFO is the communication channel."
  (org-typst--figure
   (org-typst--raw-block (org-export-format-code-default src-block info)
                         (org-element-property :language src-block))
   src-block info))

(defun org-typst-example-block (example-block _contents info)
  "Transcode EXAMPLE-BLOCK as a raw block.
INFO is the communication channel."
  (org-typst--figure
   (org-typst--raw-block (org-export-format-code-default example-block info) nil)
   example-block info))

(defun org-typst-fixed-width (fixed-width _contents info)
  "Transcode FIXED-WIDTH as a raw block.
INFO is the communication channel."
  (org-typst--figure
   (org-typst--raw-block (org-remove-indentation
                          (org-element-property :value fixed-width))
                         nil)
   fixed-width info))

(defun org-typst-export-block (export-block _contents _info)
  "Transcode EXPORT-BLOCK: its value, if it is Typst."
  (when (equal (org-element-property :type export-block) "TYPST")
    (org-element-property :value export-block)))

(defun org-typst-export-snippet (export-snippet _contents _info)
  "Transcode EXPORT-SNIPPET: its value, if it is Typst."
  (when (eq (org-export-snippet-backend export-snippet) 'typst)
    (org-element-property :value export-snippet)))

(defun org-typst-keyword (keyword _contents info)
  "Transcode KEYWORD.
\"#+typst:\" lines give their value, except in the preamble, which
the template places; \"#+toc:\" gives an outline.  INFO is the
communication channel."
  (let ((key (org-element-property :key keyword))
        (value (org-element-property :value keyword)))
    (cond
     ((equal key "TYPST")
      (unless (org-typst--preamble-keyword-p keyword info)
        (concat value "\n")))
     ((equal key "TOC")
      (let ((case-fold-search t))
        (when (string-match-p "\\<headlines\\>" value)
          (let ((depth (and (string-match "\\<[0-9]+\\>" value)
                            (string-to-number (match-string 0 value)))))
            (ignore info)
            (if depth (format "#outline(depth: %d)\n" depth) "#outline()\n"))))))))


;;;; Typst

(defun org-typst-typst-fragment (fragment _contents _info)
  "Transcode Typst math FRAGMENT: its value."
  (org-element-property :value fragment))

(defun org-typst-typst-call (call _contents _info)
  "Transcode a Typst CALL line: its value."
  (concat (org-element-property :value call) "\n"))

(defun org-typst-typst-block (block _contents _info)
  "Transcode a Typst BLOCK: its contents."
  (org-element-property :value block))

(defun org-typst--latex (latex info)
  "Return the LaTeX source LATEX in Typst.
INFO is the communication channel."
  (if-let* ((fn (plist-get info :typst-latex-function)))
      (funcall fn latex)
    (org-typst--inline-raw latex)))

(defun org-typst-latex-fragment (fragment _contents info)
  "Transcode a LaTeX FRAGMENT, see `org-typst-latex-function'.
INFO is the communication channel."
  (org-typst--latex (org-element-property :value fragment) info))

(defun org-typst-latex-environment (environment _contents info)
  "Transcode a LaTeX ENVIRONMENT, see `org-typst-latex-function'.
INFO is the communication channel."
  (concat (org-typst--latex (org-trim (org-element-property :value environment))
                            info)
          "\n"))


;;;; Special blocks

(defun org-typst--block-function (type info)
  "Return the Typst function for special blocks of TYPE, or nil.
INFO is the communication channel."
  (let ((blocks (plist-get info :typst-special-blocks)))
    (if (eq blocks t)
        type
      (cl-loop for b in blocks
               for name = (if (consp b) (car b) b)
               when (string-equal-ignore-case name type)
               return (if (consp b) (cdr b) type)))))

(defun org-typst--block-arguments (parameters)
  "Return the Org block PARAMETERS as Typst arguments.
\":key value\" becomes \"key: value\", and a key without a value
means true.  Text before the first key is a positional argument.
Keys are only recognized outside brackets and strings."
  (let ((len (length parameters))
        (depth 0) (i 0) (start 0) in-string
        key args)
    (cl-flet ((finish (end)
                (let ((value (org-trim (substring parameters start end))))
                  (cond
                   (key (push (format "%s: %s" key
                                      (if (string-empty-p value) "true" value))
                              args))
                   ((not (string-empty-p value)) (push value args))))))
      (while (< i len)
        (let ((c (aref parameters i)))
          (cond
           (in-string
            (cond ((eq c ?\\) (cl-incf i))
                  ((eq c ?\") (setq in-string nil))))
           ((eq c ?\") (setq in-string t))
           ((memq c '(?\( ?\[ ?\{)) (cl-incf depth))
           ((memq c '(?\) ?\] ?\})) (setq depth (max 0 (1- depth))))
           ((and (eq c ?:) (= depth 0)
                 (or (= i 0) (memq (aref parameters (1- i)) '(?\s ?\t)))
                 (eq i (string-match ":\\([[:alpha:]_][[:alnum:]_-]*\\)"
                                     parameters i)))
            (finish i)
            (setq key (match-string 1 parameters)
                  i (1- (match-end 0))
                  start (match-end 0)))))
        (cl-incf i))
      (finish len))
    (string-join (nreverse args) ", ")))

(defun org-typst-special-block (special-block contents info)
  "Transcode SPECIAL-BLOCK, with its CONTENTS, as a call of a Typst function.
See `org-typst-special-blocks'.  INFO is the communication channel."
  (let ((fn (org-typst--block-function
             (org-element-property :type special-block) info)))
    (if (not fn)
        contents
      (let ((args (org-typst--block-arguments
                   (or (org-element-property :parameters special-block) ""))))
        (concat "#" fn
                (if (string-empty-p args) "" (format "(%s)" args))
                "[\n" (or contents "") "]"
                (if (org-element-property :name special-block)
                    (org-typst--label special-block info)
                  "")
                "\n")))))


;;;; Lists

(defun org-typst-plain-list (_plain-list contents _info)
  "Transcode a plain list: its CONTENTS."
  contents)

(defun org-typst-item (item contents info)
  "Transcode ITEM, with its CONTENTS.
INFO is the communication channel."
  (let* ((type (org-element-property :type (org-element-parent item)))
         (counter (org-element-property :counter item))
         (marker (pcase (if (org-element-property :tag item) 'descriptive type)
                   ('ordered (if counter (format "%d. " counter) "+ "))
                   ('descriptive
                    (format "/ %s: "
                            (org-export-data (or (org-element-property :tag item)
                                                 "")
                                             info)))
                   (_ "- ")))
         (checkbox (pcase (org-element-property :checkbox item)
                     ('on "☒ ") ('off "☐ ") ('trans "◩ ")))
         (body (org-trim (or contents ""))))
    (concat marker checkbox (org-typst--indent body 2) "\n")))


;;;; Tables

(defun org-typst--table-alignments (table info)
  "Return the alignment of the columns of TABLE, as a Typst array.
INFO is the communication channel."
  (when-let* ((row (org-element-map table 'table-row
                     (lambda (r) (and (eq (org-element-property :type r) 'standard)
                                      r))
                     info t)))
    (let ((aligns (org-element-map row 'table-cell
                    (lambda (cell) (symbol-name (org-export-table-cell-alignment
                                                 cell info)))
                    info)))
      (unless (cl-every (lambda (a) (equal a "left")) aligns)
        (format "(%s)" (string-join aligns ", "))))))

(defun org-typst-table (table contents info)
  "Transcode TABLE, with its CONTENTS, as a Typst table.
INFO is the communication channel."
  (if (eq (org-element-property :type table) 'table.el)
      (org-typst--raw-block (org-element-property :value table) nil)
    (let* ((columns (cdr (org-export-table-dimensions table info)))
           (align (org-typst--table-alignments table info))
           (args (org-typst--attributes table)))
      (org-typst--figure
       (concat "table(\n  columns: " (number-to-string columns) ",\n"
               (and align (format "  align: %s,\n" align))
               (if (string-empty-p args) "" (format "  %s,\n" args))
               contents ")")
       table info))))

(defun org-typst-table-row (row contents info)
  "Transcode table ROW, with its CONTENTS.
INFO is the communication channel."
  (when (eq (org-element-property :type row) 'standard)
    (let ((header (and (org-export-table-has-header-p
                        (org-element-lineage row 'table) info)
                       (org-export-table-row-in-header-p row info))))
      (concat (if (and header (org-export-table-row-starts-header-p row info))
                  "  table.header(\n" "")
              (if header "    " "  ")
              contents "\n"
              (if (and header (org-export-table-row-ends-header-p row info))
                  "  ),\n" "")))))

(defun org-typst-table-cell (_cell contents _info)
  "Transcode a table cell, with its CONTENTS."
  (format "[%s], " (or contents "")))


;;;; Links, footnotes and targets

(defconst org-typst-inline-image-rules
  `(("file" . ,(regexp-opt '("png" "jpg" "jpeg" "gif" "svg" "webp" "pdf")))
    ("attachment" . ,(regexp-opt '("png" "jpg" "jpeg" "gif" "svg" "webp" "pdf"))))
  "Rules for links to images, see `org-export-inline-image-p'.")

(defun org-typst--image (link info)
  "Return the Typst image expression of LINK, in code mode.
INFO is the communication channel."
  (let* ((path (if (equal (org-element-property :type link) "attachment")
                   (org-attach-link-expand link)
                 (org-element-property :path link)))
         (args (org-typst--attributes
                (org-element-lineage link org-element-all-elements))))
    (ignore info)
    (org-typst--with-args (format "image(%s)" (org-typst--string path)) args)))

(defun org-typst--standalone-image (paragraph info)
  "Return PARAGRAPH as a Typst figure or image, if it is only an image.
INFO is the communication channel."
  (let ((objects (cl-remove-if (lambda (o) (and (stringp o)
                                                (not (org-string-nw-p o))))
                               (org-element-contents paragraph))))
    (when-let* ((link (car objects))
                ((null (cdr objects)))
                ((org-element-type-p link 'link))
                ((null (org-element-contents link)))
                ((org-export-inline-image-p link org-typst-inline-image-rules)))
      (org-typst--figure (org-typst--image link info) paragraph info))))

(defun org-typst-link (link desc info)
  "Transcode LINK, with description DESC.
INFO is the communication channel."
  (let ((type (org-element-property :type link))
        (path (org-element-property :path link))
        (desc (org-string-nw-p desc)))
    (cond
     ((and (not desc)
           (org-export-inline-image-p link org-typst-inline-image-rules))
      (concat "#" (org-typst--image link info)))
     ((member type '("custom-id" "fuzzy" "id"))
      (let ((dest (pcase type
                    ("fuzzy" (org-export-resolve-fuzzy-link link info))
                    ("id" (org-export-resolve-id-link link info))
                    (_ (org-export-resolve-id-link link info)))))
        (cond
         ((stringp dest)
          ;; An ID in another file.
          (or desc (org-typst--escape path)))
         ((null dest) (or desc (org-typst--escape path)))
         (desc (format "#link(%s)[%s]" (org-typst--label dest info) desc))
         ((or (and (org-element-type-p dest 'headline)
                   (org-export-numbered-headline-p dest info))
              (and (not (org-element-type-p dest '(headline target)))
                   (org-typst--captioned-p dest)))
          (concat "@" (org-typst--label-name dest info)))
         (t
          (format "#link(%s)[%s]" (org-typst--label dest info)
                  (if (org-element-type-p dest 'headline)
                      (org-export-data (org-element-property :title dest) info)
                    (org-typst--escape (or (org-element-property :value dest)
                                           path))))))))
     ((member type '("radio"))
      (or desc (org-typst--escape path)))
     ((member type '("coderef"))
      (org-typst--escape (format (org-export-get-coderef-format path desc)
                                 (org-export-resolve-coderef path info))))
     ((member type '("file" "attachment"))
      (format "#link(%s)%s" (org-typst--string path)
              (if desc (format "[%s]" desc) "")))
     ((string-match-p "\\`[a-z]+\\'" type)
      (let ((url (concat type ":" path)))
        (format "#link(%s)%s" (org-typst--string url)
                (if desc (format "[%s]" desc) ""))))
     (t (or desc (org-typst--escape path))))))

(defun org-typst-target (target _contents info)
  "Transcode TARGET as an invisible, labelled element.
INFO is the communication channel."
  (format "#metadata(none)%s" (org-typst--label target info)))

(defun org-typst-radio-target (_radio-target contents _info)
  "Transcode a radio target: its CONTENTS."
  contents)

(defun org-typst-footnote-reference (reference _contents info)
  "Transcode footnote REFERENCE.
The first reference holds the footnote, the others refer to it.
INFO is the communication channel."
  (let ((label (format "<fn-%d>" (org-export-get-footnote-number reference info))))
    (if (org-export-footnote-first-reference-p reference info)
        (format "#footnote[%s]%s"
                (org-trim (org-export-data
                           (org-export-get-footnote-definition reference info)
                           info))
                label)
      (format "#footnote(%s)" label))))


;;;; Commands

;;;###autoload
(defun org-typst-export-as-typst
    (&optional async subtreep visible-only body-only ext-plist)
  "Export the current buffer to a Typst buffer.
See `org-export-to-buffer' for ASYNC, SUBTREEP, VISIBLE-ONLY,
BODY-ONLY and EXT-PLIST."
  (interactive)
  (org-export-to-buffer 'typst "*Org Typst Export*"
    async subtreep visible-only body-only ext-plist
    (lambda () (when (fboundp 'typst-ts-mode) (typst-ts-mode)))))

;;;###autoload
(defun org-typst-export-to-typst
    (&optional async subtreep visible-only body-only ext-plist)
  "Export the current buffer to a Typst file, and return its name.
See `org-export-to-file' for ASYNC, SUBTREEP, VISIBLE-ONLY,
BODY-ONLY and EXT-PLIST."
  (interactive)
  (org-export-to-file 'typst (org-export-output-file-name ".typ" subtreep)
    async subtreep visible-only body-only ext-plist))

;;;###autoload
(defun org-typst-export-to-pdf
    (&optional async subtreep visible-only body-only ext-plist)
  "Export the current buffer to a PDF file through Typst, and return its name.
See `org-export-to-file' for ASYNC, SUBTREEP, VISIBLE-ONLY,
BODY-ONLY and EXT-PLIST."
  (interactive)
  (org-export-to-file 'typst (org-export-output-file-name ".typ" subtreep)
    async subtreep visible-only body-only ext-plist
    #'org-typst-compile))

(defun org-typst-compile (file)
  "Compile the Typst FILE to PDF with `org-typst-compiler'.
Return the name of the PDF file, or signal an error with the
compiler's output."
  (let* ((file (expand-file-name file))
         (pdf (concat (file-name-sans-extension file) ".pdf"))
         (default-directory (file-name-directory file)))
    (with-temp-buffer
      (unless (zerop (apply #'call-process org-typst-compiler nil t nil
                            "compile"
                            (append org-typst-compiler-args (list file pdf))))
        (error "Typst failed on %s:\n%s" file (string-trim (buffer-string)))))
    pdf))

(provide 'ox-typst)
;;; ox-typst.el ends here
