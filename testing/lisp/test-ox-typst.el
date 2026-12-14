;;; test-ox-typst.el --- Tests for ox-typst.el -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; Tests of the Typst export back-end.  `test-ox-typst/compile' also
;; compiles a document with typst, and is skipped without it.

;;; Code:

(require 'org-test "../testing/org-test")
(require 'ox-typst)

(defun test-ox-typst--body (text &optional ext-plist)
  "Export the Org TEXT to Typst, body only."
  (let ((org-export-with-toc nil)
        (org-export-with-section-numbers nil))
    (org-export-string-as text 'typst t ext-plist)))

(defun test-ox-typst--math (text)
  "Export the Org TEXT, with Typst math, to Typst, body only."
  (test-ox-typst--body (concat "#+STARTUP: typst\n" text)))

(ert-deftest test-ox-typst/escape ()
  "Special characters are escaped, structure at line starts too."
  (should (equal (test-ox-typst--body "a #b $c *d _e `f <g> @h [i] ~j // l\n")
                 "a \\#b \\$c \\*d \\_e \\`f \\<g\\> \\@h \\[i\\] \\~j \\/\\/ l\n"))
  (should (equal (org-typst--escape "a\\b") "a\\\\b"))
  (should (equal (test-ox-typst--body "x\n= y\n/ z\n")
                 "x\n\\= y\n\\/ z\n"))
  (should (equal (org-typst--string "a\"b\\c\nd") "\"a\\\"b\\\\c\\nd\"")))

(ert-deftest test-ox-typst/markup ()
  "Emphasis, code and line breaks."
  (should (equal (test-ox-typst--body "*a* /b/ _c_ +d+ =e= ~f`g~ x^{2} \\alpha\\\\\nh\n")
                 "#strong[a] #emph[b] #underline[c] #strike[d] `e` #raw(\"f`g\") x#super[2] α\\\nh\n")))

(ert-deftest test-ox-typst/typst ()
  "Typst math, calls, blocks and keywords pass through."
  (should (equal (test-ox-typst--math "Math $x_1$ and $ a <b> $ <eq>, see @eq.\n")
                 "Math $x_1$ and $ a <b> $ <eq>, see @eq.\n"))
  ;; Addresses are no references.
  (should (equal (test-ox-typst--math "Mail a@b.com.\n") "Mail a\\@b.com.\n"))
  ;; Without Typst math, "$" and "@" are text.
  (should (equal (test-ox-typst--body "Cost $5, see @eq.\n")
                 "Cost \\$5, see \\@eq.\n"))
  (should (equal (test-ox-typst--math "#figure(rect(), caption: [A])\n")
                 "#figure(rect(), caption: [A])\n"))
  (should (equal (test-ox-typst--math "#+begin_typst\n#let a = $x$\n#+end_typst\n")
                 "#let a = $x$\n"))
  (should (equal (test-ox-typst--body "Text\n#+typst: #pagebreak()\n")
                 "Text\n#pagebreak()\n")))

(ert-deftest test-ox-typst/preamble ()
  "\"#+typst:\" lines before the first heading form the preamble."
  (let ((out (org-export-string-as
              "#+TITLE: T\n#+typst: #let a = 1\nIntro.\n* H\n#+typst: #let b = 2\n"
              'typst nil '(:with-toc nil :section-numbers nil :with-author nil
                                     :with-date nil))))
    (should (string-match-p "#let a = 1\n\n#title()" out))
    (should (string-match-p "= H <[^>]+>\n\n#let b = 2" out))
    (should (= 1 (with-temp-buffer (insert out) (how-many "#let a = 1" 1))))
    (should-not (string-match-p "Intro\\.\n#let a" out))))

(ert-deftest test-ox-typst/special-blocks ()
  "Special blocks become calls."
  (should (equal (test-ox-typst--math
                  "#+begin_definition :name [Group]\nA set $G$.\n#+end_definition\n")
                 "#definition(name: [Group])[\nA set $G$.\n]\n"))
  (should (equal (test-ox-typst--body
                  "#+begin_theorem [A :b] :numbered :supplement \"x :y\" :f (a: 1)\nT.\n#+end_theorem\n")
                 "#theorem([A :b], numbered: true, supplement: \"x :y\", f: (a: 1))[\nT.\n]\n"))
  (should (equal (test-ox-typst--body "#+name: d\n#+begin_proof\nP.\n#+end_proof\n")
                 "#proof[\nP.\n]<d>\n"))
  ;; Only listed blocks, with a different function.
  (let ((org-typst-special-blocks '(("defn" . "definition"))))
    (should (equal (test-ox-typst--body "#+begin_defn\nD.\n#+end_defn\n")
                   "#definition[\nD.\n]\n"))
    (should (equal (test-ox-typst--body "#+begin_note\nN.\n#+end_note\n")
                   "N.\n"))))

(ert-deftest test-ox-typst/headlines ()
  "Headlines, with labels, numbering and keywords."
  (let ((out (org-export-string-as
              "* TODO A :t:\n:PROPERTIES:\n:CUSTOM_ID: a\n:END:\n* B\n:PROPERTIES:\n:UNNUMBERED: t\n:END:\n** C\n"
              'typst t '(:section-numbers t :with-tags t))))
    (should (string-match-p "^= TODO A #h(1fr) #smallcaps\\[t\\] <a>$" out))
    (should (string-match-p "^#heading(level: 1, numbering: none)\\[B\\] <" out))
    (should (string-match-p "^#heading(level: 2, numbering: none)\\[C\\] <" out))))

(ert-deftest test-ox-typst/lists ()
  "Lists, with nesting, checkboxes, terms and counters."
  (should (equal (test-ox-typst--body "- [X] a\n- [ ] b\n  more\n  - c\n")
                 "- ☒ a\n- ☐ b\n  more\n  - c\n"))
  (should (equal (test-ox-typst--body "1. a\n2. [@5] b\n")
                 "+ a\n5. b\n"))
  (should (equal (test-ox-typst--body "- t :: d\n") "/ t: d\n")))

(ert-deftest test-ox-typst/tables ()
  "Tables, with headers, alignment, captions and labels."
  (let ((out (test-ox-typst--body
              "#+name: t\n#+caption: C\n| a | b |\n|---+---|\n| x | 1 |\n")))
    (should (string-match-p "#figure(\n  table(\n    columns: 2,\n    align: (left, right),\n    table.header(\n      \\[a\\], \\[b\\], \n    ),\n    \\[x\\], \\[1\\], \n  ),\n  caption: \\[C\\],\n)<t>" out))))

(ert-deftest test-ox-typst/links ()
  "Links, cross-references and images."
  (let ((out (org-export-string-as
              "* A\n<<tg>>Go to [[A]], [[A][there]], [[tg]], [[https://x.org][X]] and [[file:a.pdf]].\n#+name: t\n#+caption: T\n| 1 |\nSee [[t]].\n#+attr_typst: :width 50%\n[[file:i.png]]\n"
              'typst t '(:section-numbers t))))
    (should (string-match-p "Go to @org[0-9a-f]+, #link(<org[0-9a-f]+>)\\[there\\]" out))
    (should (string-match-p "#link(<org[0-9a-f]+>)\\[tg\\]" out))
    (should (string-match-p "#link(\"https://x.org\")\\[X\\]" out))
    (should (string-match-p "#image(\"a.pdf\")" out))
    (should (string-match-p "See @t\\." out))
    (should (string-match-p "#image(\"i.png\", width: 50%)" out))))

(ert-deftest test-ox-typst/footnotes ()
  "Footnotes are inline, repeated ones refer to the first."
  (should (equal (test-ox-typst--body "A[fn:1] b[fn:1].\n\n[fn:1] Note.\n")
                 "A#footnote[Note.]<fn-1> b#footnote(<fn-1>).\n")))

(ert-deftest test-ox-typst/blocks ()
  "Source, example, quote and verse blocks."
  (should (equal (test-ox-typst--body "#+begin_src py\nx = \"```\"\n#+end_src\n")
                 "````py\nx = \"```\"\n````\n"))
  (should (equal (test-ox-typst--body "#+begin_quote\nQ.\n#+end_quote\n")
                 "#quote(block: true)[\nQ.\n]\n"))
  (should (equal (test-ox-typst--body "#+begin_verse\na\nb\n#+end_verse\n")
                 "#block[\na \\\nb\n]\n")))

(ert-deftest test-ox-typst/compile ()
  "A document using most features compiles with typst."
  (skip-unless (executable-find org-typst-compiler))
  (let* ((dir (make-temp-file "ox-typst-" t))
         (file (expand-file-name "doc.org" dir)))
    (unwind-protect
        (progn
          (with-temp-file (expand-file-name "box.svg" dir)
            (insert "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"9\" height=\"9\"><rect width=\"9\" height=\"9\"/></svg>"))
          (with-temp-file file
            (insert "#+TITLE: T /x/
#+AUTHOR: A
#+STARTUP: typst
#+OPTIONS: toc:t
#+typst: #let definition(name: none, body) = block[*Def* #name: #body]
#+typst: #set math.equation(numbering: \"(1)\")
* Intro
:PROPERTIES:
:CUSTOM_ID: intro
:END:
Text with *bold*, a#b, 50% and \\$, $x^2$ and
$ a + b $ <eq>
See @eq, [[#intro]] and [[Tab]].[fn:1]
#+begin_definition :name [G]
A set $G$.
#+end_definition
#figure(rect(width: 1cm), caption: [R])
#+begin_typst
#let c = 1
#+end_typst
* Tab
:PROPERTIES:
:UNNUMBERED: t
:END:
#+caption: T
| a | b |
|---+---|
| 1 | 2 |
- [X] one
- t :: two
#+begin_src elisp
(message \"```\")
#+end_src
#+attr_typst: :width 1cm
[[file:box.svg]]
\\(x\\) stays.

[fn:1] Note.
"))
          (with-current-buffer (find-file-noselect file)
            (unwind-protect
                (should (file-exists-p (org-typst-export-to-pdf)))
              (kill-buffer))))
      (delete-directory dir t))))

(provide 'test-ox-typst)
;;; test-ox-typst.el ends here
