#!/usr/bin/env python3
"""The site's product name, in one command.

  python3 tools/site-name.py "New name"   write the name everywhere the site shows it
  python3 tools/site-name.py --check      exit 1 if the name shows anywhere it should not

The name lives in the NAME constant at the top of the script in docs/index.html. The same value
is repeated as plain text for visitors without JavaScript (the nav lockup, the title and meta
tags, the first-open cards, the app's file name in the Terminal fold) and as --name in docs/tokens.css. This keeps
those copies equal. Links (the repository and the download file) are not changed here."""
import html, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PAGE = os.path.join(ROOT, "docs", "index.html")
TOKENS = os.path.join(ROOT, "docs", "tokens.css")
CONST = re.compile(r'(const NAME = ")([^"]*)(";)')
TOKEN = re.compile(r'(--name: ")([^"]*)(";)')


def render(page, name):
    safe = html.escape(name, quote=True)
    js = name.replace("\\", "\\\\").replace('"', '\\"')
    page = CONST.sub(lambda m: m.group(1) + js + m.group(3), page, count=1)
    page = re.sub(r"(<[a-z]+[^>]*\bdata-name>)[^<]*(</)", lambda m: m.group(1) + safe + m.group(2), page)
    fill = lambda tpl: html.escape(html.unescape(tpl).replace("{name}", name), quote=True)
    page = re.sub(r'(<meta[^>]*\bdata-tpl="([^"]*)"[^>]*\bcontent=")[^"]*(")',
                  lambda m: m.group(1) + fill(m.group(2)) + m.group(3), page)
    page = re.sub(r'(<(title|code)[^>]*\bdata-tpl="([^"]*)"[^>]*>)[^<]*(</\2>)',
                  lambda m: m.group(1) + fill(m.group(3)) + m.group(4), page)
    return page


def check(page, tokens):
    name = CONST.search(page).group(2)
    bad = []
    if render(page, name) != page:
        bad.append("the plain-text copies in index.html differ from the NAME constant")
    if TOKEN.search(tokens).group(2) != name:
        bad.append("--name in tokens.css differs from the NAME constant")
    # outside the allowed places the name must not appear as a word: strip them, then search
    rest = CONST.sub("", page)
    rest = re.sub(r"<!--.*?-->", "", rest, flags=re.S)
    rest = re.sub(r"<[a-z]+[^>]*\bdata-name>[^<]*</[a-z]+>", "", rest)
    rest = re.sub(r"<meta[^>]*\bdata-tpl=[^>]*>", "", rest)
    rest = re.sub(r"<(title|code)[^>]*\bdata-tpl=[^>]*>[^<]*</\1>", "", rest)
    rest = re.sub(r'(href|src|srcset|content)="[^"]*"', "", rest)   # addresses are not words on the page
    rest = re.sub(r'"https://[^"]*"|/releases/latest/download/[\w.]+', "", rest)
    for m in re.finditer(r"\b" + re.escape(name) + r"\b", rest, flags=re.I):
        bad.append("the name appears outside the allowed places: ..." + rest[max(0, m.start() - 50):m.end() + 30].replace("\n", " ") + "...")
    return name, bad


def main():
    page, tokens = open(PAGE).read(), open(TOKENS).read()
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    if sys.argv[1] == "--check":
        name, bad = check(page, tokens)
        print("name:", name)
        for b in bad:
            print("FAIL:", b)
        print("ok: the name is in the nav lockup, the title and meta tags, the first-open cards and the Terminal fold only" if not bad else "")
        sys.exit(1 if bad else 0)
    name = sys.argv[1]
    open(PAGE, "w").write(render(page, name))
    css = name.replace("\\", "\\\\").replace('"', '\\"')
    open(TOKENS, "w").write(TOKEN.sub(lambda m: m.group(1) + css + m.group(3), tokens, count=1))
    print("name set to", name)


if __name__ == "__main__":
    main()
