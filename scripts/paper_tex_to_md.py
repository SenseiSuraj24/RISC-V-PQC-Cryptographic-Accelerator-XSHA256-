#!/usr/bin/env python3
"""Make the GitHub-readable paper/manuscript/paper.md from paper.tex. Handles only the LaTeX used in that file.
  python3 scripts/paper_tex_to_md.py"""
import os, re
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "paper", "manuscript")
s = open(os.path.join(D, "paper.tex"), encoding="utf8").read()
s = re.sub(r"\\input\{(.+?)\}", lambda m: open(os.path.join(D, m.group(1)), encoding="utf8").read(), s)
s = re.sub(r"(?m)(?<!\\)%.*$", "", s)
title = re.search(r"\\title\{(.+?)\}\n", s).group(1)
s = s[s.index("\\begin{abstract}"):s.index("\\end{document}")]
cites = {k: i + 1 for i, k in enumerate(re.findall(r"\\bibitem\{(.+?)\}", s))}
labels = {}
for kind, env in (("fig", r"figure\*?"), ("tab", r"table\*?")):
    for i, b in enumerate(re.findall(r"\\begin\{%s\}.*?\\end\{%s\}" % (env, env), s, re.S)): labels[re.search(r"\\label\{(.+?)\}", b).group(1)] = str(i + 1)
secs = [x for x in re.findall(r"\\section\{.+?\}\s*(?:\\label\{(.+?)\})?", s)]
for i, l in enumerate(secs):
    if l: labels[l] = str(i + 1)

def inline(t):
    t = re.sub(r"\\cite\{(.+?)\}", lambda m: "[" + ", ".join(str(cites[c.strip()]) for c in m.group(1).split(",")) + "]", t)
    t = re.sub(r"\\ref\{(.+?)\}", lambda m: labels[m.group(1)], t)
    t = re.sub(r"\\texttt\{(.+?)\}", r"`\1`", t); t = re.sub(r"\\emph\{(.+?)\}", r"*\1*", t)
    t = re.sub(r"\\textbf\{(.+?)\}", r"**\1**", t); t = re.sub(r"\\url\{(.+?)\}", r"<\1>", t)
    t = t.replace("$\\times$", "×").replace("$-1$", "−1").replace("\\\"a", "ä").replace("$\\Delta$", "Δ").replace("$\\times$", "×")
    t = re.sub(r"(?<!\\)~", " ", t).replace("\\%", "%").replace("\\&", "&").replace("``", "“").replace("''", "”")
    return re.sub(r"(?<!-)---?(?!-)", "–", t)

def table(m):
    b = m.group(0); cap = inline(re.search(r"\\caption\{(.+)\}\n?\\label|\\caption\{(.+)\}", b).group(1) or ""); n = labels[re.search(r"\\label\{(.+?)\}", b).group(1)]
    body = re.search(r"\\begin\{tabular\}\{.*\}\n(.*?)\\end\{tabular\}", b, re.S).group(1)
    rows = []
    for l in re.sub(r"\\(top|mid|bottom)rule", "", body).split("\\\\"):
        if not l.strip(): continue
        r = []
        for c in re.split(r"(?<!\\)&", l):
            c = c.strip(); q = re.match(r"\\multicolumn\{(\d+)\}\{.+?\}\{(.*)\}$", c)
            r += [inline(q.group(2))] + [""] * (int(q.group(1)) - 1) if q else [inline(c)]
        rows.append(r)
    w = max(map(len, rows)); assert all(len(r) == w for r in rows), (n, [len(r) for r in rows])
    if rows[0][0] == "":  # two header rows: put the group name in front of each column
        g = ""; h = []
        for a, c in zip(rows[0], rows[1]):
            g = a or g; h.append((g + ": " + c) if g else c)
        rows = [h] + rows[2:]
    return "\n**Table %s.** %s\n\n" % (n, cap) + "\n".join(["| " + " | ".join(rows[0]) + " |", "|" + "---|" * w] + ["| " + " | ".join(r) + " |" for r in rows[1:]]) + "\n"

def figure(m):
    b = m.group(0); n = labels[re.search(r"\\label\{(.+?)\}", b).group(1)]
    return "\n![Figure %s](%s)\n\n**Figure %s.** %s\n" % (n, re.search(r"\\includegraphics.*?\{(.+?)\}", b).group(1).replace(".pdf", ".png"), n, inline(re.search(r"\\caption\{(.+)\}", b).group(1)))

s = re.sub(r"\\begin\{table\*?\}.*?\\end\{table\*?\}", table, s, flags=re.S)
s = re.sub(r"\\begin\{figure\*?\}.*?\\end\{figure\*?\}", figure, s, flags=re.S)
s = s.replace("\\begin{abstract}", "## Abstract").replace("\\end{abstract}", "")
s = re.sub(r"\\begin\{IEEEkeywords\}\s*(.*?)\s*\\end\{IEEEkeywords\}", r"**Keywords:** \1", s, flags=re.S)
s = re.sub(r"\\begin\{equation\}\s*(.*?)\s*\\end\{equation\}", lambda m: "\n$$" + m.group(1).replace("\n", " ") + "$$\n", s, flags=re.S)
k = [0, 0]
def sec(m):
    if m.group(1) == "sub": k[1] += 1; return "### %d.%d %s" % (k[0], k[1], m.group(3))
    if m.group(2): return "## " + m.group(3)
    k[0] += 1; k[1] = 0; return "## %d. %s" % (k[0], m.group(3))
s = re.sub(r"\\(sub)?section(\*)?\{(.+?)\}", sec, s); s = re.sub(r"\\label\{.+?\}\n?", "", s)
s = re.sub(r"\\begin\{thebibliography\}\{00\}", "## References\n", s).replace("\\end{thebibliography}", "")
s = re.sub(r"\\bibitem\{(.+?)\}", lambda m: "%d." % cites[m.group(1)], s)
s = re.sub(r"\\(begin|end)\{itemize\}\n?", "\n", s).replace("\\item ", "- ")
parts = s.split("\n"); s = "\n".join(p if p.startswith(("|", "$$", "![")) else inline(p) for p in parts)
left = set(re.findall(r"\\[a-zA-Z]+", re.sub(r"\$+[^$]+\$+", "", s))); assert not left, left
s = re.sub(r"\n{3,}", "\n\n", s).strip()
open(os.path.join(D, "paper.md"), "w", encoding="utf8", newline="\n").write(
    "<!-- generated from paper.tex by scripts/paper_tex_to_md.py, do not edit -->\n# " + title + "\n\n*Draft. Author names and venue to be added.*\n\n" + s + "\n")
print("paper.md written")
