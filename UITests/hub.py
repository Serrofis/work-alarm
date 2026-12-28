"""A stand-in for the hub with made-up data, as big as a busy real calendar."""
import json
import sys
import threading
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlsplit

today = datetime.now().astimezone().replace(hour=0, minute=0, second=0, microsecond=0)


def at(day, hour=0.0):
    return (today + timedelta(days=day, hours=hour)).isoformat()


def timed(id, day, hour, length, **more):
    return {"id": id, "status": "confirmed", "start": {"dateTime": at(day, hour)}, "end": {"dateTime": at(day, hour + length)}, **more}


def whole(id, day, days=1, **more):
    return {"id": id, "status": "confirmed", "start": {"date": at(day)[:10]}, "end": {"date": at(day + days)[:10]}, **more}


STILL = "still" in sys.argv
LOCK = threading.Lock()
ROTA = {"summary": "EM Shift", "description": "From EM Shifts sheet"}
work = [d for d in range(-30, 60) if d % 7 not in (3, 4)]
personal = [timed(f"rota-{d}", d, 7, 8.5, **ROTA) for d in work]
personal += [whole(f"rota-{d}", d, **{**ROTA, "summary": "Day off"}) for d in range(-30, 60) if d % 7 in (3, 4)]
personal += [timed("untitled", 1, 23, 3), whole("trip", 2, 5, summary="Trip"), timed("long", 1, 12, 60, summary="Festival")]
EVENTS = {
    "personal": personal,
    "together": [timed(f"dinner-{d}", d, 18, 2, summary="Dinner", location="Home") for d in range(-30, 120, 3) if d],
    "g1:someone@example.com": [timed(f"m{d}-{n}", d, 8 + n, 0.5, summary=f"Meeting {n}", recurringEventId=f"m{n}") for d in range(-50, 120) if d for n in range(9)],
    "s1:holidays": [whole(f"h{d}", d, summary="Holiday") for d in range(-50, 120, 9)],
}
ANSWERS = {
    "/api/cal/shifts": {"updated": at(0, 0.1), "items": [{"start": at(d, 7), "end": at(d, 15.5)} for d in work if 0 <= d < 15]},
    "/api/cal/users/me/calendarList": {"items": [{"id": id, "summary": id, "shared": id == "together"} for id in EVENTS]},
    "/api/cal/tasks": {"items": [{"id": str(n), "title": f"Task {n}", "due": at(n)[:10] if n % 2 else "", "done": n > 20, "shared": n % 5 == 0} for n in range(40)]},
    "/api/cal/front": {
        "weather": {"now": 14.2, "high": 16, "low": 9, "code": "PartlyCloudyD", "rainFrom": at(0, 23.9), "sunset": at(0, 17.15), "updated": at(0)},
        "steps": 6240, "sleep": {"asleep": 401, "start": at(0, -0.7), "end": at(0, 6.4)}, "box": {"ok": True, "down": 0}, "power": {"today": 0.41, "currency": "EUR"}, "unreadMail": None,
        "news": [{"id": str(n), "title": f"Headline {n}, long enough that it has to be cut at the end of the line", "site": "A site", "url": "https://example.com/?a=1&b=2", "at": at(0, -n)} for n in range(6)],
    },
    "/api/cal/daysoff": {"both": [at(3)[:10], at(4)[:10]]},
}
for id, events in EVENTS.items():
    ANSWERS[f"/api/cal/calendars/{id}/events"] = {"items": events}


def now_ms():
    return int(datetime.now().timestamp() * 1000)


def wish(id, kind, label, title=None, when=None):
    return {"id": id, "kind": kind, "label": label, **({"title": title, "when": when} if title else {})}


CARD = {"id": "c1", "at": now_ms(), "until": now_ms() + 8 * 3600_000, "topic": "evening", "state": "open", "label": "Tonight, dry until 21:00", "title": "Both free from 18:00",
        "detail": "It stays dry.", "why": "You are both free tonight.", "buttons": [wish("find", "think", "Find something")]}
OTHER = {"id": "c2", "at": now_ms(), "until": now_ms() + 8 * 3600_000, "topic": "strike", "state": "open", "label": "Wed, shift 07:00", "title": "Headline: metro strike",
         "detail": "Not checked yet.", "why": "You start early.", "buttons": [wish("check", "lookup", "Check strike"), wish("no", "dismiss", "Not now")]}
ANSWER = {"label": "Tonight, two that fit", "text": "Both fit.", "buttons": [], "sources": [], "rows": [
    {"title": "Perfect Days", "detail": "2 h 4", "add": wish("film", "event", "Add", "Perfect Days", at(1)[:10] + "T19:00")},
    {"title": "Walk by the sea", "detail": "14\u00b0, dry", "add": wish("walk", "event", "Add", "Walk by the sea", at(1)[:10] + "T18:30")}]}
BANK = wish("bank", "task", "Add reminder", "Call the bank", at(2)[:10])
TALK = []
ABOUT = {"tell": ["concerts", "films"], "never": ["football"], "quiet": True, "perDay": 5, "claudeMax": 120, "style": "black", "names": [],
         "read": {"calendar": True, "weather": True, "sleep": True, "media": True, "box": True, "news": True, "notes": False, "mail": False}}


def late():
    """After the events have had the live card to themselves."""
    return Hub.connected and datetime.now() - Hub.connected > timedelta(seconds=240)


def assistant(method, part, sent):
    """Answers like the assistant on the box: (status, body)."""
    if (method, part) == ("GET", "feed"):
        return 200, {"at": now_ms(), "looked": now_ms(), "face": "report", "style": ABOUT["style"], "cards": [CARD, OTHER] if STILL or late() else [], "used": {"today": 3, "max": 120}}
    if (method, part) == ("GET", "talk"):
        return 200, {"talk": TALK}
    if (method, part) == ("GET", "sent"):
        return 200, {"sent": [CARD, OTHER]}
    if part == "about":
        for key, value in sent.items():
            ABOUT[key] = {**ABOUT["read"], **value} if key == "read" else value
        return 200, ABOUT
    if (method, part) == ("POST", "talk"):
        reply = {"label": "", "text": "Your next day off is Thursday. I can add it for then.", "rows": [], "buttons": [BANK], "sources": []}
        TALK.extend([{"n": 1, "at": now_ms(), "who": "serr", "text": sent["text"]}, {"n": 2, "at": now_ms(), "who": "him", **reply}])
        return 200, {"reply": reply}
    if (method, part) == ("POST", "press"):
        if sent["button"] == "find":
            CARD.update(state="answered", answer=ANSWER, answered=True)
            return 200, {"card": CARD}
        button = next((b for b in [BANK] + [row["add"] for row in ANSWER["rows"]] if b["id"] == sent["button"]), None)
        if not button:
            return 404, {"error": "That button is gone."}
        card = {"card": CARD} if "card" in sent else {}
        if sent.get("undone"):
            button["done"] = False
            return 200, card
        if button.get("done"):
            return 409, {"error": "That is added already."}
        button["done"] = True
        return 200, {**card, "do": {"type": button["kind"], "title": button["title"], "when": button["when"]}}
    return 403, {"error": {"message": "not allowed"}}


def move_shift():
    """With the argument "still" there is no shift today and nothing rings. Otherwise today's shift moves, so that its first alarm rings, and the live card appears by itself, 90 seconds after the app connects."""
    now = datetime.now().astimezone()
    shift = {"start": (now + timedelta(minutes=31, seconds=30)).isoformat(), "end": (now + timedelta(hours=3)).isoformat()}
    feed = ANSWERS["/api/cal/shifts"]
    feed["items"] = ([] if STILL else [shift]) + [item for item in feed["items"] if item["start"] > at(1)]


def add_events():
    """One that starts 80 seconds after the app reads it, one for later, and a daily one between them that the app hides."""
    now = datetime.now().astimezone()
    for name, start in [("Card event", now + timedelta(seconds=80)), ("Live Ops Standup", now + timedelta(minutes=20)), ("Later event", now + timedelta(hours=2))]:
        EVENTS["together"].append({"id": name, "status": "confirmed", "summary": name, "location": "Home",
                                   "start": {"dateTime": start.isoformat()}, "end": {"dateTime": (start + timedelta(hours=1)).isoformat()}})


class Hub(BaseHTTPRequestHandler):
    connected = None
    has_events = False

    def do_GET(self):
        with LOCK:   # The app asks for several things at once.
            if not Hub.connected:
                Hub.connected = datetime.now()
                move_shift()
            if not STILL and not Hub.has_events and datetime.now() - Hub.connected > timedelta(seconds=110):
                Hub.has_events = True
                add_events()
        path = unquote(urlsplit(self.path).path)
        if self.assistant("GET", path, {}):
            return
        answer = ANSWERS.get(path)
        self.reply(200 if answer else 404, answer or {"error": "not found"})

    def reply(self, status, answer=None):
        body = b"" if answer is None else json.dumps(answer).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def sent(self):
        return json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")

    def assistant(self, method, path, sent):
        if not path.startswith("/api/cal/assistant/"):
            return False
        self.reply(*assistant(method, path.rsplit("/", 1)[1], sent))
        return True

    def do_PUT(self):
        self.assistant("PUT", urlsplit(self.path).path, self.sent())

    def do_PATCH(self):
        """Ticking a task."""
        change, id = self.sent(), urlsplit(self.path).path.rsplit("/", 1)[1]
        for item in ANSWERS["/api/cal/tasks"]["items"]:
            if item["id"] == id:
                item["done"] = change["done"]
        self.reply(200, {})

    def do_POST(self):
        path, sent = unquote(urlsplit(self.path).path), self.sent()
        if self.assistant("POST", path, sent):
            return
        new = {"id": f"new-{now_ms()}", "status": "confirmed", **sent}
        items = ANSWERS["/api/cal/tasks" if path == "/api/cal/tasks" else path]["items"]
        items.append({"due": "", "done": False, **new} if path == "/api/cal/tasks" else new)
        self.reply(200, new)

    def do_DELETE(self):
        path, _, id = unquote(urlsplit(self.path).path).rpartition("/")
        items = ANSWERS[path]["items"]
        items[:] = [item for item in items if item["id"] != id]
        self.reply(204)


ThreadingHTTPServer(("", 8123), Hub).serve_forever()
