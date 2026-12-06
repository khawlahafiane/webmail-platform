import os
import re
import time

import requests
from opentelemetry import trace
from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
from opentelemetry.sdk.resources import Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor
from opentelemetry.trace import Status, StatusCode

BASE = os.getenv("TARGET", "http://roundcube")
USER = os.getenv("MAIL_USER", "alice")
PWD = os.getenv("MAIL_PASSWORD", "alice123")
INTERVAL = int(os.getenv("INTERVAL", "30"))

provider = TracerProvider(resource=Resource.create({"service.name": "webmail-synthetic"}))
provider.add_span_processor(
    BatchSpanProcessor(OTLPSpanExporter(endpoint=os.getenv("OTLP", "http://tempo:4318/v1/traces")))
)
trace.set_tracer_provider(provider)
tracer = trace.get_tracer("synthetic")


def annotate(span, resp):
    span.set_attribute("http.status_code", resp.status_code)
    span.set_attribute("http.url", resp.url)
    if resp.status_code >= 400:
        span.set_status(Status(StatusCode.ERROR, "HTTP %d" % resp.status_code))


def scenario():
    s = requests.Session()
    with tracer.start_as_current_span("parcours-utilisateur"):
        with tracer.start_as_current_span("1-page-de-connexion") as sp:
            r = s.get(BASE + "/", timeout=20)
            annotate(sp, r)
            m = re.search(r'name="_token"\s+value="([^"]+)"', r.text)
            token = m.group(1) if m else ""
        with tracer.start_as_current_span("2-authentification") as sp:
            r = s.post(
                BASE + "/?_task=login",
                data={"_task": "login", "_action": "login", "_timezone": "UTC",
                      "_url": "", "_token": token, "_user": USER, "_pass": PWD},
                timeout=20,
            )
            annotate(sp, r)
            if "_task=mail" not in r.url:
                sp.set_status(Status(StatusCode.ERROR, "echec de connexion"))
        with tracer.start_as_current_span("3-boite-de-reception") as sp:
            r = s.get(BASE + "/?_task=mail&_mbox=INBOX", timeout=20)
            annotate(sp, r)


while True:
    try:
        scenario()
        print("parcours ok", flush=True)
    except Exception as e:
        print("parcours en erreur :", e, flush=True)
    time.sleep(INTERVAL)
