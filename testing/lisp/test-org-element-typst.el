;;; test-org-element-typst.el --- Tests for Typst syntax in org-element  -*- lexical-binding: t; -*-

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Typst fragments ("$...$" with `org-element-typst-math'), Typst
;; blocks ("#+begin_typst") and Typst calls ("#figure(...)").

;;; Code:

(require 'org-test "../testing/org-test")
(require 'org-element)

(defmacro test-org-element-typst--with (text &rest body)
  "Run BODY in an Org buffer holding TEXT, with Typst math.
TEXT may contain \"<point>\", as in `org-test-with-temp-text'."
  (declare (indent 1) (debug t))
  `(org-test-with-temp-text ,text
     (setq-local org-element-typst-math t)
     ,@body))

(defun test-org-element-typst--context ()
  "Return (TYPE VALUE) of the object or element at point."
  (let ((datum (org-element-context)))
    (list (org-element-type datum) (org-element-property :value datum))))

(defun test-org-element-typst--types ()
  "Return the types of the elements of the buffer's first section."
  (mapcar #'org-element-type
          (org-element-contents
           (car (org-element-contents (org-element-parse-buffer 'element))))))


;;;; Fragments

(ert-deftest test-org-element-typst/fragment-parser ()
  "Test `typst-fragment' parser."
  ;; Inline and display math.
  (should (equal '(typst-fragment "$x^2$")
                 (test-org-element-typst--with "A <point>$x^2$ b."
                   (test-org-element-typst--context))))
  (should (equal '(typst-fragment "$ a + b $")
                 (test-org-element-typst--with "A <point>$ a + b $ b."
                   (test-org-element-typst--context))))
  ;; Display math over several lines of a paragraph.
  (should (equal '(typst-fragment "$\n  a + b\n$")
                 (test-org-element-typst--with "Text\n<point>$\n  a + b\n$\nmore."
                   (test-org-element-typst--context))))
  ;; Unlike LaTeX "$", Typst "$" may be followed by any character.
  (should (equal '(typst-fragment "$x$")
                 (test-org-element-typst--with "<point>$x$a"
                   (test-org-element-typst--context))))
  ;; Escaped dollar signs are text.
  (should-not (eq 'typst-fragment
                  (test-org-element-typst--with "It costs \\<point>$5."
                    (org-element-type (org-element-context)))))
  (should (equal '(typst-fragment "$y$")
                 (test-org-element-typst--with "\\$5 and <point>$y$"
                   (test-org-element-typst--context))))
  ;; ... but not after an escaped backslash.
  (should (equal '(typst-fragment "$y$")
                 (test-org-element-typst--with "\\\\<point>$y$"
                   (test-org-element-typst--context))))
  ;; Escapes, strings and nested content do not close math.
  (should (equal '(typst-fragment "$ a \\$ b $")
                 (test-org-element-typst--with "<point>$ a \\$ b $"
                   (test-org-element-typst--context))))
  (should (equal '(typst-fragment "$ \"a $ b\" $")
                 (test-org-element-typst--with "<point>$ \"a $ b\" $"
                   (test-org-element-typst--context))))
  (should (equal '(typst-fragment "$ #box[$x$] + y $")
                 (test-org-element-typst--with "<point>$ #box[$x$] + y $"
                   (test-org-element-typst--context))))
  (should (equal '(typst-fragment "$ #f(\")\", $x$) $")
                 (test-org-element-typst--with "<point>$ #f(\")\", $x$) $"
                   (test-org-element-typst--context))))
  ;; Unbalanced brackets in math are fine: they are not code.
  (should (equal '(typst-fragment "$[0, 1)$")
                 (test-org-element-typst--with "<point>$[0, 1)$"
                   (test-org-element-typst--context))))
  ;; Unclosed math is text.
  (should-not (eq 'typst-fragment
                  (test-org-element-typst--with "<point>$x + y"
                    (org-element-type (org-element-context)))))
  ;; Math does not continue past its paragraph.
  (should-not (eq 'typst-fragment
                  (test-org-element-typst--with "<point>$x\n\ny$"
                    (org-element-type (org-element-context)))))
  ;; Markup around math does not reach into it.
  (should (equal '(typst-fragment "$a * b * c$")
                 (test-org-element-typst--with "<point>$a * b * c$"
                   (test-org-element-typst--context))))
  ;; Post blank.
  (should (= 2 (test-org-element-typst--with "$x$  b"
                 (org-element-property :post-blank (org-element-context)))))
  ;; Fragments are found in other containers too.
  (should (eq 'typst-fragment
              (test-org-element-typst--with "* Title <point>$x$"
                (org-element-type (org-element-context)))))
  (should (eq 'typst-fragment
              (test-org-element-typst--with "| <point>$x$ |"
                (org-element-type (org-element-context)))))
  (should (eq 'typst-fragment
              (test-org-element-typst--with "- item <point>$x$"
                (org-element-type (org-element-context))))))

(ert-deftest test-org-element-typst/fragment-syntax-switch ()
  "Test that `org-element-typst-math' selects the meaning of \"$\"."
  ;; Off: "$" is LaTeX, and "$ x $" is no fragment.
  (should (eq 'latex-fragment
              (org-test-with-temp-text "<point>$x$"
                (org-element-type (org-element-context)))))
  (should-not (org-test-with-temp-text "<point>$ x $"
                (memq (org-element-type (org-element-context))
                      '(latex-fragment typst-fragment))))
  ;; On: LaTeX delimiters other than "$" stay LaTeX.
  (should (eq 'latex-fragment
              (test-org-element-typst--with "<point>\\(x\\)"
                (org-element-type (org-element-context)))))
  (should (eq 'latex-fragment
              (test-org-element-typst--with "<point>\\[x\\]"
                (org-element-type (org-element-context)))))
  ;; STARTUP options.
  (should (eq 'typst-fragment
              (org-test-with-temp-text "#+STARTUP: typstmath\n<point>$ x $"
                (org-mode-restart)
                (org-element-type (org-element-context)))))
  (should (eq 'latex-fragment
              (org-test-with-temp-text "#+STARTUP: latexmath\n<point>$x$"
                (setq-local org-element-typst-math t)
                (org-mode-restart)
                (org-element-type (org-element-context)))))
  ;; Changing the option resets the cache.
  (should
   (equal '(latex-fragment typst-fragment)
          (let ((org-element-use-cache t))
            (org-test-with-temp-text "<point>$x$"
              (list (org-element-type (org-element-context))
                    (progn (setq-local org-element-typst-math t)
                           (org-element-type (org-element-context)))))))))


;;;; Blocks

(ert-deftest test-org-element-typst/block-parser ()
  "Test `typst-block' parser."
  (should
   (equal "#set text(red)\n- not a list\n* not a heading\n"
          (org-test-with-temp-text
              "#+begin_typst\n#set text(red)\n- not a list\n,* not a heading\n#+end_typst"
            (org-element-property :value (org-element-at-point)))))
  ;; No Typst math needed.
  (should (eq 'typst-block
              (org-test-with-temp-text "#+BEGIN_TYPST\nx\n#+END_TYPST\n"
                (org-element-type (org-element-at-point)))))
  ;; Parameters.
  (should (equal ":preview no"
                 (org-test-with-temp-text "#+begin_typst :preview no\nx\n#+end_typst"
                   (org-element-property :parameters (org-element-at-point)))))
  ;; Unclosed blocks are paragraphs.
  (should (eq 'paragraph
              (org-test-with-temp-text "#+begin_typst\nx\n"
                (org-element-type (org-element-at-point)))))
  ;; Blank lines after the block.
  (should (= 2 (org-test-with-temp-text "#+begin_typst\nx\n#+end_typst\n\n\nText"
                 (org-element-property :post-blank (org-element-at-point))))))


;;;; Calls

(ert-deftest test-org-element-typst/call-parser ()
  "Test `typst-call' parser."
  (should (equal '(typst-call "#figure(image(\"a.png\"))\n")
                 (test-org-element-typst--with "#figure(image(\"a.png\"))\n"
                   (test-org-element-typst--context))))
  ;; Over several lines, which may look like Org syntax.
  ;; Headings still end it, as they end blocks.
  (let ((call "#diagram(\n  node((0,0), $A$),\n\n- edge(\"->\"),\n| x\n)\n"))
    (should (equal (list 'typst-call call)
                   (test-org-element-typst--with (concat call "Text.")
                     (test-org-element-typst--context))))
    (should (equal '(typst-call paragraph)
                   (test-org-element-typst--with (concat call "Text.")
                     (test-org-element-typst--types)))))
  ;; Content arguments, method names and a label.
  (should (eq 'typst-call
              (test-org-element-typst--with "#cetz.canvas({ line((0, 0), (1, 1)) })[x] <fig:a>"
                (org-element-type (org-element-at-point)))))
  (should (eq 'typst-call
              (test-org-element-typst--with "  #box[a [nested] $x$]"
                (org-element-type (org-element-at-point)))))
  ;; A call ends a paragraph.
  (should (equal '(paragraph typst-call paragraph)
                 (test-org-element-typst--with "Text\n#figure[x]\nMore."
                   (test-org-element-typst--types))))
  ;; Not calls: no arguments, text after, unbalanced, comments.
  (dolist (text '("#hashtag" "#f(x) and text" "#f(x" "#f(x))" "# comment"
                  "#f(\"a)\"" "#f([x)"))
    (should-not (memq 'typst-call
                      (test-org-element-typst--with text
                        (test-org-element-typst--types)))))
  ;; Brackets in strings, raw text and comments do not count.
  (should (eq 'typst-call
              (test-org-element-typst--with "#f(\")\", `]`, // )\n)"
                (org-element-type (org-element-at-point)))))
  (should (eq 'typst-call
              (test-org-element-typst--with "#f(/* ) */ x)"
                (org-element-type (org-element-at-point)))))
  ;; Calls need Typst math.
  (should (eq 'paragraph
              (org-test-with-temp-text "#figure[x]"
                (org-element-type (org-element-at-point)))))
  ;; Affiliated keywords.
  (should (equal '("Cap")
                 (test-org-element-typst--with "#+name: fig\n#+caption: Cap\n#figure[x]"
                   (org-element-map (org-element-parse-buffer) 'typst-call
                     (lambda (c) (substring-no-properties
                                   (org-element-interpret-data
                                    (car (org-element-property :caption c)))))))))
  ;; The call does not reach past its section.
  (should (eq 'paragraph
              (test-org-element-typst--with "* A\n#f(\n* B\n)"
                (forward-line 1)
                (org-element-type (org-element-at-point))))))


;;;; Interpretation and cache

(ert-deftest test-org-element-typst/interpreter ()
  "Test that Typst syntax round-trips."
  (let ((text "#+typst: #import \"@preview/physica:0.9.3\": *

Inline $x^2$ and display $ a + b $.

#figure(
  $ integral f $,
) <fig:a>

#+begin_typst :x y
,* item
#+end_typst
"))
    (should (equal text
                   (test-org-element-typst--with text
                     (org-element-interpret-data (org-element-parse-buffer)))))))

(ert-deftest test-org-element-typst/cache ()
  "Test that edits to Typst calls keep the cache correct."
  (dolist (edit
           (list
            ;; Delete the closing line: the call becomes a paragraph.
            (lambda () (search-forward ")\n") (replace-match ""))
            ;; Unbalance a middle line.
            (lambda () (search-forward "node(") (replace-match "node(("))
            ;; Make a paragraph line a call.
            (lambda () (search-forward "Text") (replace-match "#f[x]"))
            ;; Rebalance after unbalancing.
            (lambda ()
              (search-forward "node(") (replace-match "node((")
              (org-element-at-point)
              (goto-char (point-min))
              (search-forward "node((") (replace-match "node("))))
    (let ((org-element-use-cache t))
      (test-org-element-typst--with
          "* H\n#diagram(\n  node(a),\n  edge(b)\n)\nText\n\nAfter $x$.\n"
        ;; Fill the cache.
        (org-element-map (org-element-parse-buffer) 'typst-call #'ignore)
        (goto-char (point-max))
        (while (> (point) (point-min))
          (org-element-at-point)
          (forward-line -1))
        (goto-char (point-min))
        (funcall edit)
        ;; Every line agrees with a fresh parse.
        (goto-char (point-min))
        (while (not (eobp))
          (let ((cached (org-element-at-point))
                (fresh (let ((org-element-use-cache nil))
                         (org-element-at-point))))
            (should (equal (list (org-element-type cached)
                                 (org-element-begin cached)
                                 (org-element-end cached))
                           (list (org-element-type fresh)
                                 (org-element-begin fresh)
                                 (org-element-end fresh)))))
          (forward-line 1))))))

(provide 'test-org-element-typst)
;;; test-org-element-typst.el ends here
