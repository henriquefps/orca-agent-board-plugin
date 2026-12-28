#!/usr/bin/env python3
"""The program of the page. What the bot knows is in library.json, in its home; the files of the app are made from it.

  python3 app/books.py build                         writes data.json and parts/ beside this file
  echo '{"request": "search", "params": {"text": "sea"}}' | python3 app/books.py      answers one request, as the page gets it
"""
import fcntl, json, os, sys, unicodedata

APP = os.path.dirname(os.path.abspath(__file__))
LIBRARY = os.path.join(APP, "..", "library.json")
MOST = 200  # results of a search


def write(path, value):
    """The whole file at once, and only when it is another: a reader never finds half of one."""
    text = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    if os.path.exists(path) and open(path, encoding="utf-8").read() == text:
        return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(path + ".tmp", path)


def load():
    with open(LIBRARY, encoding="utf-8") as f:
        return json.load(f)


def build(library):
    months, genres = {}, {g: [0, 0] for g in library["genres"]}
    for b in sorted(library["books"], key=lambda b: (b["finished"], b["id"]), reverse=True):
        months.setdefault(b["finished"][:7], []).append(b)
        genres[b["genre"]][0] += 1
        genres[b["genre"]][1] += b["pages"]
    for month, books in months.items():
        write(os.path.join(APP, "parts", month + ".json"), {"books": books})
    for name in os.listdir(os.path.join(APP, "parts")):
        if name.endswith(".json") and name[:-5] not in months:
            os.remove(os.path.join(APP, "parts", name))
    write(os.path.join(APP, "data.json"), {
        "noun": library["noun"], "status": library.get("status", ""), "items": library["ideas"], "notification": library.get("notification"),
        "library": {"today": library["today"], "reading": library.get("reading"),
                    "months": [{"month": m, "books": len(b), "pages": sum(x["pages"] for x in b)} for m, b in sorted(months.items())],
                    "genres": [{"genre": g, "books": n, "pages": p} for g, (n, p) in sorted(genres.items(), key=lambda x: -x[1][0])]}})


def plain(s):
    return "".join(c for c in unicodedata.normalize("NFD", s) if not unicodedata.combining(c)).lower()


def search(library, text="", genre=None, book=None):
    words = plain(text or "").split()
    found = [b for b in library["books"] if (not genre or b["genre"] == genre) and (not book or b["id"] == book)
             and all(w in plain(" ".join([b["title"], b["author"], b["genre"], b.get("note", "")])) for w in words)]
    found.sort(key=lambda b: b["finished"], reverse=True)
    return {"result": {"books": found[:MOST], "count": len(found)}}


def change(library, book, key, value, said):
    """One field of one book, with the way back."""
    b = next((b for b in library["books"] if b["id"] == book), None)
    if b is None:
        return {"error": 'This book is no longer in the library.'}
    old, b[key] = b.get(key, ""), value
    write(LIBRARY, library)
    build(library)
    return {"result": b, "said": said, "undo": {"request": "set_" + key, "params": {"book": book, key: old}}}


def answer(request, params):
    library = load()
    if request == "search":
        return search(library, **params)
    if request == "set_genre":
        if params["genre"] not in library["genres"]:
            return {"error": 'There is no such genre.'}
        return change(library, params["book"], "genre", params["genre"], 'Genre: ' + params["genre"])
    if request == "set_page":
        reading, old = library["reading"], library["reading"]["page"]
        reading["page"] = min(params["page"], reading["pages"])
        write(LIBRARY, library)
        build(library)
        return {"result": reading, "said": 'Page ' + str(reading["page"]), "undo": {"request": "set_page", "params": {"page": old}}}
    if request == "set_note":
        return change(library, params["book"], "note", params["note"].strip(), 'Note saved')
    return {"error": "unknown request"}


# One at a time, also when the bot builds while the owner corrects something.
with open(LIBRARY + ".lock", "w") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    if sys.argv[1:] == ["build"]:
        build(load())
    else:
        asked = json.load(sys.stdin)
        json.dump(answer(asked["request"], asked["params"]), sys.stdout, ensure_ascii=False)
