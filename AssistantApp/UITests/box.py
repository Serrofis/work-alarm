"""A stand-in for the assistant on the box, with made-up answers."""
import json
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit


def ms(hours=0.0):
    return int((datetime.now().timestamp() + hours * 3600) * 1000)


FIND = {"id": "find", "kind": "think", "label": "Find something"}
EVENING = {"id": "c1", "at": ms(), "until": ms(8), "topic": "evening", "state": "open", "label": "Tonight, dry until 21:00", "title": "Both free from 18:00",
           "detail": "It stays dry.", "why": "You are both free tonight.", "buttons": [FIND]}
FILM = {"id": "film", "kind": "event", "label": "Add", "title": "Perfect Days", "when": (datetime.now() + timedelta(days=1)).strftime("%Y-%m-%dT19:00")}
ANSWER = {"label": "Tonight, one that fits", "text": "It fits.", "buttons": [], "sources": [], "rows": [{"title": "Perfect Days", "detail": "2 h 4", "add": FILM}]}
BANK = {"id": "bank", "kind": "task", "label": "Add reminder", "title": "Call the bank", "when": datetime.now().strftime("%Y-%m-%d")}
TRAIN = {"id": "c2", "at": ms(), "until": ms(1.6), "topic": "train", "state": "open", "label": "", "title": "Train", "detail": "", "why": "You asked.", "pinned": True, "countTo": ms(1.5),
         "buttons": [{"id": "gone", "kind": "dismiss", "label": "Done"}]}
CARDS, TALK, ADDED = [EVENING], [], []
ABOUT = {"tell": ["concerts"], "never": [], "quiet": True, "perDay": 5, "claudeMax": 120, "style": "black", "names": [],
         "read": {"calendar": True, "weather": True, "sleep": True, "media": True, "box": True, "news": True, "notes": False, "mail": False}}


def feed():
    return {"at": ms(), "looked": ms(), "face": "report", "style": ABOUT["style"], "cards": CARDS, "show": [card["id"] for card in reversed(CARDS)], "used": {"today": 3, "max": 120}}


def answer(method, part, sent):
    if method == "GET":
        return 200, {"feed": feed(), "talk": {"talk": TALK}, "sent": {"sent": CARDS}, "about": ABOUT}[part]
    if (method, part) == ("DELETE", "talk"):
        TALK.clear()
        return 204, None
    if part == "about":
        for key, value in sent.items():
            ABOUT[key] = {**ABOUT["read"], **value} if key == "read" else value
        return 200, ABOUT
    if part == "talk":
        reply = {"label": "", "rows": [], "buttons": [], "sources": [], "text": "Six minutes for a soft yolk, nine for a firm one.\n\nStart counting when the water boils again.", "short": "Six minutes soft, nine firm."}
        more = {}
        if "bank" in sent["text"]:
            reply.update(text="I can add it for today.", short="I can add it for today.", buttons=[BANK])
        if "train" in sent["text"]:
            CARDS.append(TRAIN)
            reply.update(text="It is on your live card.", short="It is on your live card.")
            more = {"cards": CARDS, "show": feed()["show"]}
        TALK.extend([{"n": 1, "at": ms(), "who": "serr", "text": sent["text"]}, {"n": 2, "at": ms(), "who": "him", **reply}])
        return 200, {"reply": {**reply, **more}}
    button = sent["button"]
    if button == "find":
        EVENING.update(state="answered", answer=ANSWER)
        return 200, {"card": EVENING}
    if button == "gone":
        CARDS.remove(TRAIN)
        return 200, {"card": None}
    wish = {"bank": BANK, "film": FILM}[button]
    card = {"card": EVENING} if button == "film" else {}
    wish["done"] = not sent.get("undone")
    return 200, {**card, **({"do": {"type": wish["kind"], "title": wish["title"], "when": wish["when"]}} if wish["done"] else {})}


class Box(BaseHTTPRequestHandler):
    def handle_any(self):
        path = urlsplit(self.path).path
        sent = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if self.headers.get("Authorization") != "Bearer test":
            status, body = 401, {"error": {"message": "no"}}
        elif path.startswith("/api/cal/assistant/"):
            status, body = answer(self.command, path.rsplit("/", 1)[1], sent)
        elif self.command == "DELETE":
            ADDED.remove(path.rsplit("/", 1)[1])   # Fails when it was never added.
            status, body = 204, None
        else:
            ADDED.append(f"new{len(ADDED)}")
            status, body = 200, {"id": ADDED[-1], **sent}
        data = b"" if body is None else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = do_PUT = do_DELETE = handle_any


ThreadingHTTPServer(("", 8124), Box).serve_forever()
